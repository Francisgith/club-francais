// POST /functions/v1/payments-callback/{operator}/{token}
// Webhook de l'opérateur Telma : sécurisé par le jeton porté dans l'URL.
//
// IMPORTANT : déployer cette fonction SANS vérification JWT :
//   supabase functions deploy payments-callback --no-verify-jwt
//
// Le contenu du callback n'est jamais cru sur parole : il sert uniquement à identifier
// la cotisation. Le statut réel est toujours confirmé auprès de l'opérateur (checkStatus).
import { jsonResponse } from '../_shared/cors.ts';
import {
  findCotisationByReference,
  serviceClient,
  settleCotisation,
} from '../_shared/cotisations.ts';
import { checkStatus, isSupportedOperator } from '../_shared/telma.ts';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Comparaison en temps constant : on compare les empreintes SHA-256 (longueur fixe). */
async function tokensMatch(expected: string, received: string): Promise<boolean> {
  const encoder = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest('SHA-256', encoder.encode(expected)),
    crypto.subtle.digest('SHA-256', encoder.encode(received)),
  ]);

  const left = new Uint8Array(a);
  const right = new Uint8Array(b);

  let mismatch = 0;
  for (let i = 0; i < left.length; i += 1) {
    mismatch |= left[i] ^ right[i];
  }

  return mismatch === 0;
}

Deno.serve(async (req: Request) => {
  // Appel serveur à serveur : pas de CORS. POST et PUT acceptés (selon l'opérateur).
  if (req.method !== 'POST' && req.method !== 'PUT') {
    return jsonResponse({ status: 'error', message: 'Méthode non autorisée.' }, 405);
  }

  try {
    // Le chemin est /payments-callback/{operator}/{token}
    // (ne jamais journaliser l'URL complète : elle contient le secret)
    const segments = new URL(req.url).pathname.split('/').filter(Boolean);
    const operator = segments[segments.length - 2] ?? '';
    const token = segments[segments.length - 1] ?? '';

    const expectedToken = Deno.env.get('MM_CALLBACK_TOKEN') ?? '';

    if (
      !expectedToken ||
      !isSupportedOperator(operator) ||
      !(await tokensMatch(expectedToken, token))
    ) {
      return jsonResponse({ status: 'error', message: 'Accès refusé.' }, 403);
    }

    const body = await req.json().catch(() => null);
    const reference =
      body?.requestingOrganisationTransactionReference ??
      body?.originalTransactionReference ??
      body?.serverCorrelationId ??
      body?.reference ??
      null;

    if (typeof reference !== 'string' || reference.trim().length === 0) {
      return jsonResponse({ status: 'error', message: 'Référence invalide.' }, 422);
    }

    const db = serviceClient();
    const cotisation = await findCotisationByReference(db, reference.trim());

    if (!cotisation) {
      return jsonResponse({ status: 'error', message: 'Cotisation introuvable.' }, 404);
    }

    if (cotisation.statut === 'en_attente') {
      const status = await checkStatus(
        {
          id: cotisation.id,
          amount: Number(cotisation.montant),
          for_month: cotisation.mois,
          reference: cotisation.id,
          transaction_reference: cotisation.reference_transaction,
        },
        operator,
      );

      // Mise à jour conditionnelle : sans effet si le polling a déjà tranché.
      await settleCotisation(db, cotisation, status);
    }

    // Réponse minimale : l'opérateur n'a pas à recevoir les données de la cotisation.
    return jsonResponse({ status: 'ok' });
  } catch (error) {
    console.error('payments-callback', error);
    return jsonResponse({ status: 'error', message: 'Erreur interne.' }, 500);
  }
});