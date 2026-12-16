// POST /functions/v1/payments-initiate
// Lance un débit Mobile Money (Yas / MVola) pour la cotisation du mois.
import type { SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import { corsHeaders, jsonResponse } from '../_shared/cors.ts';
import {
  COTISATION_AMOUNT,
  type Cotisation,
  findCotisationByUserMonth,
  getUserFromRequest,
  insertCotisation,
  isPendingRecent,
  serviceClient,
  settleCotisation,
  toPayload,
  updateCotisation,
} from '../_shared/cotisations.ts';
import {
  charge,
  checkStatus,
  isSupportedOperator,
  isValidPhone,
  normalizePhone,
} from '../_shared/telma.ts';

const LAUNCH_FAILED_MESSAGE =
  "Le paiement n'a pas pu être lancé. Vérifiez le numéro ou réessayez plus tard.";

function paidResponse(cotisation: Cotisation, forMonth: string): Response {
  return jsonResponse(
    {
      status: 'warning',
      message: `La cotisation de ${forMonth} est déjà réglée.`,
      data: toPayload(cotisation),
    },
    409,
  );
}

function pendingResponse(cotisation: Cotisation): Response {
  return jsonResponse(
    {
      status: 'warning',
      message: 'Une demande de paiement est déjà en cours. Confirmez-la sur votre téléphone.',
      data: toPayload(cotisation),
    },
    409,
  );
}

/**
 * Faut-il refuser une nouvelle demande à cause d'une cotisation existante ?
 * Renvoie la réponse à envoyer, ou null si on peut (re)lancer le paiement.
 */
async function blockedByExisting(
  db: SupabaseClient,
  existing: Cotisation,
  forMonth: string,
): Promise<Response | null> {
  if (existing.statut === 'paye') {
    return paidResponse(existing, forMonth);
  }

  if (existing.statut === 'en_attente') {
    if (isPendingRecent(existing)) {
      return pendingResponse(existing);
    }

    // Demande ancienne : avant de relancer un débit, on vérifie qu'elle n'a pas
    // abouti entre-temps, pour ne jamais faire payer deux fois.
    if (isSupportedOperator(existing.operateur)) {
      const real = await checkStatus(
        {
          id: existing.id,
          amount: Number(existing.montant),
          for_month: existing.mois,
          reference: existing.id,
          transaction_reference: existing.reference_transaction,
        },
        existing.operateur,
      );

      if (real === 'valide') {
        return paidResponse(await settleCotisation(db, existing, real), forMonth);
      }
    }
  }

  return null;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return jsonResponse({ status: 'error', message: 'Méthode non autorisée.' }, 405);
  }

  try {
    const user = await getUserFromRequest(req);
    if (!user) {
      return jsonResponse({ status: 'error', message: 'Session invalide.' }, 401);
    }

    const payload = await req.json().catch(() => null);
    const operator = payload?.operator;
    const phone = typeof payload?.phone === 'string' ? payload.phone.trim() : '';
    const forMonth = payload?.for_month;
    const amount = payload?.amount;

    if (!isSupportedOperator(operator)) {
      return jsonResponse(
        { status: 'error', message: 'Opérateur non supporté (Yas ou MVola).' },
        422,
      );
    }

    if (phone.length === 0 || phone.length > 25) {
      return jsonResponse({ status: 'error', message: 'Numéro de téléphone requis.' }, 422);
    }

    if (typeof forMonth !== 'string' || !/^\d{4}-(0[1-9]|1[0-2])$/.test(forMonth)) {
      return jsonResponse({ status: 'error', message: 'Mois invalide.' }, 422);
    }

    // Le montant réel est toujours celui du serveur ; le client ne peut pas le changer.
    if (amount !== undefined && amount !== null && Number(amount) !== COTISATION_AMOUNT) {
      return jsonResponse({ status: 'error', message: 'Montant invalide.' }, 422);
    }

    const msisdn = normalizePhone(phone);
    if (!isValidPhone(msisdn)) {
      return jsonResponse({ status: 'error', message: 'Numéro de téléphone invalide.' }, 422);
    }

    const db = serviceClient();
    const existing = await findCotisationByUserMonth(db, user.id, forMonth);

    if (existing) {
      const blocked = await blockedByExisting(db, existing, forMonth);
      if (blocked) return blocked;
    }

    // Nouvelle tentative : date_paiement reste vide tant que le paiement n'a pas abouti.
    const attempt = {
      operateur: operator,
      numero_yas: msisdn,
      montant: COTISATION_AMOUNT,
      statut: 'en_attente',
      date_paiement: null,
      reference_transaction: null,
      derniere_tentative: new Date().toISOString(),
      derniere_verification: null,
    };

    // « On prend la main » de façon atomique : si deux requêtes arrivent en même temps,
    // une seule passe (la ligne ne se met à jour que si elle n'a pas bougé entre-temps,
    // et l'insertion est protégée par la contrainte unique (user_id, mois)).
    let cotisation = existing
      ? await updateCotisation(db, existing.id, attempt, {
          statut: existing.statut,
        })
      : await insertCotisation(db, { user_id: user.id, mois: forMonth, ...attempt });

    if (!cotisation) {
      const current = await findCotisationByUserMonth(db, user.id, forMonth);

      if (current?.statut === 'paye') return paidResponse(current, forMonth);
      if (current?.statut === 'en_attente') return pendingResponse(current);

      return jsonResponse(
        { status: 'error', message: "Impossible d'enregistrer la demande de cotisation." },
        500,
      );
    }

    let result;
    try {
      result = await charge(
        {
          id: cotisation.id,
          amount: COTISATION_AMOUNT,
          for_month: forMonth,
          reference: cotisation.id,
        },
        operator,
        msisdn,
      );
    } catch (error) {
      const detail = error instanceof Error ? error.message : String(error);
      console.error('Mobile Money : lancement impossible', cotisation.id, error);
      await updateCotisation(db, cotisation.id, { statut: 'echoue' }, { statut: 'en_attente' });
      return jsonResponse({ status: 'error', message: detail || LAUNCH_FAILED_MESSAGE }, 503);
    }

    if (!result.reference) {
      console.error('Mobile Money : aucune référence renvoyée', cotisation.id);
      await updateCotisation(db, cotisation.id, { statut: 'echoue' }, { statut: 'en_attente' });
      return jsonResponse({ status: 'error', message: LAUNCH_FAILED_MESSAGE }, 503);
    }

    // La référence opérateur est indispensable pour suivre le paiement : on réessaie une fois.
    const reference = { reference_transaction: result.reference };
    let saved = await updateCotisation(db, cotisation.id, reference);
    if (!saved) saved = await updateCotisation(db, cotisation.id, reference);

    if (!saved) {
      // Le débit est parti : on ne peut plus annuler. On garde une trace pour réconcilier à la main.
      console.error(
        'CRITIQUE : référence opérateur non enregistrée',
        cotisation.id,
        result.reference,
      );
    }

    cotisation = saved ?? { ...cotisation, reference_transaction: result.reference };

    return jsonResponse(
      {
        status: 'success',
        message: 'Demande envoyée, confirmez sur votre téléphone',
        redirect_url: result.redirect_url,
        data: toPayload(cotisation),
      },
      201,
    );
  } catch (error) {
    console.error('payments-initiate', error);
    return jsonResponse({ status: 'error', message: 'Erreur interne.' }, 500);
  }
});