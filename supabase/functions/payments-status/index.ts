// POST /functions/v1/payments-status  { id: "<uuid de cotisation>" }
// Renvoie le statut réel d'une cotisation (polling depuis l'application).
import { corsHeaders, jsonResponse } from '../_shared/cors.ts';
import {
  findCotisation,
  getUserFromRequest,
  serviceClient,
  settleCotisation,
  toPayload,
  updateCotisation,
  wasPolledRecently,
} from '../_shared/cotisations.ts';
import { checkStatus, isSupportedOperator } from '../_shared/telma.ts';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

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
    const id = payload?.id;

    if (typeof id !== 'string' || !UUID_REGEX.test(id)) {
      return jsonResponse({ status: 'error', message: 'Paiement introuvable.' }, 404);
    }

    const db = serviceClient();
    let cotisation = await findCotisation(db, id);

    // Anti-IDOR : on ne renvoie que ses propres cotisations (même réponse si inexistante).
    if (!cotisation || cotisation.user_id !== user.id) {
      return jsonResponse({ status: 'error', message: 'Paiement introuvable.' }, 404);
    }

    // On n'interroge l'opérateur que si la cotisation est en attente, suivie par une
    // référence, et pas déjà vérifiée à l'instant (limite les appels répétés du polling).
    if (
      cotisation.statut === 'en_attente' &&
      isSupportedOperator(cotisation.operateur) &&
      cotisation.reference_transaction &&
      !wasPolledRecently(cotisation)
    ) {
      await updateCotisation(db, cotisation.id, {
        derniere_verification: new Date().toISOString(),
      });

      const status = await checkStatus(
        {
          id: cotisation.id,
          amount: Number(cotisation.montant),
          for_month: cotisation.mois,
          reference: cotisation.id,
          transaction_reference: cotisation.reference_transaction,
        },
        cotisation.operateur,
      );

      // Mise à jour conditionnelle : ne touche qu'une cotisation encore « en_attente ».
      cotisation = await settleCotisation(db, cotisation, status);
    }

    return jsonResponse({ status: 'success', data: toPayload(cotisation) });
  } catch (error) {
    console.error('payments-status', error);
    return jsonResponse({ status: 'error', message: 'Erreur interne.' }, 500);
  }
});