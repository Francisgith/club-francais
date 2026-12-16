import { createClient, type SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import { COTISATION_AMOUNT, type OperatorStatus } from './telma.ts';

/** Une demande « en attente » plus récente que ça bloque toute nouvelle demande. */
export const PENDING_COOLDOWN_MINUTES = 5;

/** Intervalle minimal entre deux interrogations de l'opérateur pour une même cotisation. */
export const MIN_POLL_INTERVAL_SECONDS = 2;

const OPERATOR_STATUS_TO_COTISATION: Record<OperatorStatus, string> = {
  valide: 'paye',
  annule: 'echoue',
  en_attente: 'en_attente',
};

export interface Cotisation {
  id: string;
  user_id: string;
  mois: string;
  montant: number;
  operateur: string;
  numero_yas: string | null;
  reference_transaction: string | null;
  statut: string;
  date_paiement: string | null;
  derniere_tentative: string | null;
  derniere_verification: string | null;
  created_at?: string;
}

let cachedServiceClient: SupabaseClient | null = null;

export function serviceClient(): SupabaseClient {
  if (cachedServiceClient) return cachedServiceClient;

  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');

  if (!url || !key) {
    throw new Error('Supabase configuration manquante (URL ou SERVICE_ROLE_KEY).');
  }

  cachedServiceClient = createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  return cachedServiceClient;
}

/** Identifie l'utilisateur à partir du JWT Supabase porté par la requête. */
export async function getUserFromRequest(req: Request): Promise<{ id: string } | null> {
  const authHeader = req.headers.get('Authorization') ?? '';
  const token = authHeader.replace(/^Bearer\s+/i, '').trim();

  if (!token) return null;

  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');

  if (!url || !anonKey) return null;

  const client = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await client.auth.getUser();

  if (error || !data?.user) return null;

  return { id: data.user.id };
}

/**
 * Les fonctions de lecture lèvent une exception en cas d'erreur base de données :
 * « introuvable » (null) et « erreur » ne doivent jamais être confondus, sinon on
 * risque par exemple de créer un doublon de paiement.
 */
export async function findCotisation(
  db: SupabaseClient,
  id: string,
): Promise<Cotisation | null> {
  const { data, error } = await db.from('cotisations').select('*').eq('id', id).maybeSingle();
  if (error) throw error;
  return (data as Cotisation) ?? null;
}

export async function findCotisationByReference(
  db: SupabaseClient,
  reference: string,
): Promise<Cotisation | null> {
  if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(reference)) {
    const byId = await findCotisation(db, reference);
    if (byId) return byId;
  }

  const { data, error } = await db
    .from('cotisations')
    .select('*')
    .eq('reference_transaction', reference)
    .maybeSingle();

  if (error) throw error;
  return (data as Cotisation) ?? null;
}

export async function findCotisationByUserMonth(
  db: SupabaseClient,
  userId: string,
  mois: string,
): Promise<Cotisation | null> {
  const { data, error } = await db
    .from('cotisations')
    .select('*')
    .eq('user_id', userId)
    .eq('mois', mois)
    .maybeSingle();

  if (error) throw error;
  return (data as Cotisation) ?? null;
}

/** Renvoie null si une cotisation existe déjà pour ce (user, mois) : contrainte d'unicité. */
export async function insertCotisation(
  db: SupabaseClient,
  payload: Record<string, unknown>,
): Promise<Cotisation | null> {
  const { data, error } = await db.from('cotisations').insert(payload).select().single();

  if (error) {
    if (error.code === '23505') return null;
    throw error;
  }

  return data as Cotisation;
}

/**
 * Met à jour une cotisation.
 * `expected` rend la mise à jour conditionnelle (compare-and-set) : la ligne n'est
 * modifiée que si ses colonnes ont encore ces valeurs. Renvoie null si aucune ligne
 * ne correspond (un autre processus a déjà agi) ou en cas d'erreur.
 */
export async function updateCotisation(
  db: SupabaseClient,
  id: string,
  payload: Record<string, unknown>,
  expected: Record<string, unknown> = {},
): Promise<Cotisation | null> {
  let query = db.from('cotisations').update(payload).eq('id', id);

  for (const [column, value] of Object.entries(expected)) {
    query = value === null ? query.is(column, null) : query.eq(column, value);
  }

  const { data, error } = await query.select().maybeSingle();

  if (error) {
    console.error('updateCotisation', error);
    return null;
  }

  return (data as Cotisation) ?? null;
}

export function operatorStatusToStatut(status: OperatorStatus): string {
  return OPERATOR_STATUS_TO_COTISATION[status];
}

/**
 * Applique le statut confirmé par l'opérateur, une seule fois :
 * seule une cotisation encore « en_attente » peut changer d'état.
 * Si un autre processus a déjà tranché (callback, autre poll), on relit la base.
 */
export async function settleCotisation(
  db: SupabaseClient,
  cotisation: Cotisation,
  status: OperatorStatus,
): Promise<Cotisation> {
  if (status === 'en_attente') return cotisation;

  const statut = operatorStatusToStatut(status);

  const updated = await updateCotisation(
    db,
    cotisation.id,
    {
      statut,
      date_paiement: statut === 'paye' ? new Date().toISOString() : null,
    },
    { statut: 'en_attente' },
  );

  if (updated) return updated;

  return (await findCotisation(db, cotisation.id)) ?? cotisation;
}

/** Formate une cotisation pour l'application mobile (sans les champs internes). */
export function toPayload(cotisation: Cotisation): Record<string, unknown> {
  const {
    user_id: _userId,
    derniere_tentative: _tentative,
    derniere_verification: _verification,
    ...visible
  } = cotisation;

  const statut = cotisation.statut;
  const clientStatus =
    statut === 'paye' ? 'valide' : statut === 'echoue' ? 'annule' : 'en_attente';

  return {
    ...visible,
    status: clientStatus,
    // Référence côté opérateur (serverCorrelationId), pas un numéro de reçu officiel.
    receipt_number: cotisation.reference_transaction ?? null,
    transaction_reference: cotisation.reference_transaction ?? null,
    amount: cotisation.montant ?? COTISATION_AMOUNT,
    for_month: cotisation.mois ?? null,
    payment_operator: cotisation.operateur ?? null,
    payment_date: cotisation.date_paiement ?? null,
  };
}

function isWithin(timestamp: string | null | undefined, windowMs: number): boolean {
  if (!timestamp) return false;
  const parsed = Date.parse(timestamp);
  if (Number.isNaN(parsed)) return false;
  return parsed > Date.now() - windowMs;
}

/** La dernière demande de paiement date de moins de PENDING_COOLDOWN_MINUTES. */
export function isPendingRecent(cotisation: Cotisation): boolean {
  return isWithin(
    cotisation.derniere_tentative ?? cotisation.created_at,
    PENDING_COOLDOWN_MINUTES * 60 * 1000,
  );
}

/** L'opérateur a déjà été interrogé il y a moins de MIN_POLL_INTERVAL_SECONDS. */
export function wasPolledRecently(cotisation: Cotisation): boolean {
  return isWithin(cotisation.derniere_verification, MIN_POLL_INTERVAL_SECONDS * 1000);
}

export { COTISATION_AMOUNT };