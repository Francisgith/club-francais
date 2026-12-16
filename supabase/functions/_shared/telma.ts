// Passerelle Mobile Money Telma : Yas Money et MVola utilisent la même API.
// Portage fidèle de l'ancien service Laravel MobileMoneyGateway.

export const OPERATORS = ['yas', 'mvola'] as const;
export type Operator = (typeof OPERATORS)[number];
export type OperatorStatus = 'valide' | 'annule' | 'en_attente';

export const COTISATION_AMOUNT = 1000;

/** Délai maximal d'un appel à l'opérateur (évite de bloquer l'Edge Function). */
const HTTP_TIMEOUT_MS = 10_000;

export function isSupportedOperator(value: unknown): value is Operator {
  return typeof value === 'string' && (OPERATORS as readonly string[]).includes(value);
}

export function normalizePhone(phone: string): string {
  let digits = phone.replace(/\D/g, '');
  if (digits.startsWith('261')) {
    digits = '0' + digits.slice(3);
  }
  return digits;
}

export function isValidPhone(phone: string): boolean {
  return /^03\d{8}$/.test(phone);
}

interface TelmaConfig {
  baseUrl: string;
  consumerKey: string;
  consumerSecret: string;
  merchantMsisdn: string;
  partnerName: string;
  callbackToken: string;
}

function telmaConfig(): TelmaConfig {
  const rawBaseUrl = Deno.env.get('MVOLA_BASE_URL') ?? Deno.env.get('MVOLA_BASE_URL ');
  const baseUrl = (rawBaseUrl?.trim() || 'https://api.mvola.mg').replace(/\/+$/, '');
  const consumerKey = (Deno.env.get('MVOLA_CONSUMER_KEY') ?? Deno.env.get('MVOLA_CONSUMER_KEY '))?.trim() ?? '';
  const consumerSecret = (Deno.env.get('MVOLA_CONSUMER_SECRET') ?? Deno.env.get('MVOLA_CONSUMER_SECRET '))?.trim() ?? '';
  const merchantMsisdn = (Deno.env.get('MVOLA_MERCHANT_MSISDN') ?? Deno.env.get('MVOLA_MERCHANT_MSISDN '))?.trim() ?? '';
  const callbackToken = (Deno.env.get('MM_CALLBACK_TOKEN') ?? Deno.env.get('MM_CALLBACK_TOKEN '))?.trim() ?? '';

  const missing = [
    ['MVOLA_CONSUMER_KEY', consumerKey],
    ['MVOLA_CONSUMER_SECRET', consumerSecret],
    ['MVOLA_MERCHANT_MSISDN', merchantMsisdn],
    ['MM_CALLBACK_TOKEN', callbackToken],
  ].filter(([, value]) => !value).map(([name]) => name);

  if (missing.length > 0) {
    throw new Error(`Configuration Mobile Money manquante : ${missing.join(', ')}.`);
  }

  return {
    baseUrl,
    consumerKey,
    consumerSecret,
    merchantMsisdn,
    partnerName: (Deno.env.get('MVOLA_PARTNER_NAME') ?? Deno.env.get('MVOLA_PARTNER_NAME '))?.trim() || 'Club Francais',
    callbackToken,
  };
}

/** fetch avec délai maximal. */
function http(url: string, init: RequestInit = {}): Promise<Response> {
  return fetch(url, { ...init, signal: AbortSignal.timeout(HTTP_TIMEOUT_MS) });
}

let cachedToken: { value: string; expiresAt: number } | null = null;

async function getAccessToken(): Promise<string> {
  const config = telmaConfig();

  if (cachedToken && Date.now() < cachedToken.expiresAt) {
    return cachedToken.value;
  }

  const response = await http(`${config.baseUrl}/token`, {
    method: 'POST',
    headers: {
      Authorization: 'Basic ' + btoa(`${config.consumerKey}:${config.consumerSecret}`),
      'Cache-Control': 'no-cache',
      'Content-Type': 'application/x-www-form-urlencoded',
    },
    body: new URLSearchParams({
      grant_type: 'client_credentials',
      scope: 'EXT_INT_MVOLA_SCOPE',
    }),
  });

  const body = await response.json().catch(() => null);

  if (!response.ok || !body?.access_token) {
    const errorDetail = body?.error_description || body?.error || JSON.stringify(body) || `HTTP ${response.status}`;
    console.error('Jeton Mobile Money introuvable', response.status, body);
    throw new Error(`Authentification Telma/MVola impossible (${response.status}: ${errorDetail}). Vérifiez vos Consumer Key et Secret.`);
  }

  // Durée de vie fournie par l'opérateur (avec une marge de sécurité), 1 h par défaut.
  const ttl = Number(body.expires_in);
  const lifetimeSeconds = Number.isFinite(ttl) && ttl > 0 ? ttl : 3600;

  cachedToken = {
    value: body.access_token,
    expiresAt: Date.now() + Math.max(lifetimeSeconds - 60, 30) * 1000,
  };

  return cachedToken.value;
}

function callbackUrl(operator: Operator, token: string): string {
  const supabaseUrl = (Deno.env.get('SUPABASE_URL') ?? '').replace(/\/+$/, '');
  return `${supabaseUrl}/functions/v1/payments-callback/${operator}/${token}`;
}

function buildHeaders(correlationId: string, operator: Operator): Record<string, string> {
  const config = telmaConfig();

  return {
    Version: '1.0',
    'X-CorrelationID': correlationId,
    UserLanguage: 'FR',
    UserAccountIdentifier: `msisdn;${config.merchantMsisdn}`,
    partnerName: config.partnerName,
    'Cache-Control': 'no-cache',
    'X-Callback-URL': callbackUrl(operator, config.callbackToken),
  };
}

export interface GatewayPayment {
  id: string;
  amount: number;
  for_month: string;
  reference: string;
  transaction_reference?: string | null;
}

export interface ChargeResult {
  status: string;
  reference: string | null;
  redirect_url: string | null;
}

export async function charge(
  payment: GatewayPayment,
  operator: Operator,
  phone: string,
): Promise<ChargeResult> {
  const config = telmaConfig();
  const correlationId = crypto.randomUUID();
  const originalReference = payment.reference;

  const response = await http(
    `${config.baseUrl}/mvola/mm/transactions/type/merchantpay/1.0.0/`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${await getAccessToken()}`,
        ...buildHeaders(correlationId, operator),
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        amount: String(Math.trunc(payment.amount)),
        currency: 'Ar',
        descriptionText: `Cotisation ${payment.for_month}`,
        requestDate: new Date().toISOString(),
        requestingOrganisationTransactionReference: originalReference,
        originalTransactionReference: originalReference,
        debitParty: [{ key: 'msisdn', value: phone }],
        creditParty: [{ key: 'msisdn', value: config.merchantMsisdn }],
        metadata: [{ key: 'partnerName', value: config.partnerName }],
      }),
    },
  );

  const body = await response.json().catch(() => null);

  if (response.status === 401) {
    cachedToken = null; // jeton rejeté : on en redemandera un au prochain appel
  }

  if (!response.ok) {
    const errorDetail = body?.descriptionText || body?.message || JSON.stringify(body) || `HTTP ${response.status}`;
    console.error('Demande Mobile Money refusée', response.status, body);
    throw new Error(`Demande refusée par Telma/MVola (${response.status}: ${errorDetail}).`);
  }

  return {
    status: 'en_attente',
    reference: body?.serverCorrelationId ?? null,
    redirect_url: body?.redirectUrl ?? null,
  };
}

/**
 * Interroge l'opérateur. En cas de doute (erreur réseau, réponse inattendue,
 * statut inconnu), on renvoie 'en_attente' : on ne conclut jamais à un échec
 * ou à un succès sans preuve.
 */
export async function checkStatus(
  payment: GatewayPayment,
  operator: Operator,
): Promise<OperatorStatus> {
  const transactionReference = payment.transaction_reference;

  if (!transactionReference) {
    return 'en_attente';
  }

  try {
    const config = telmaConfig();

    const response = await http(
      `${config.baseUrl}/mvola/mm/transactions/type/merchantpay/1.0.0/status/${
        encodeURIComponent(transactionReference)
      }`,
      {
        headers: {
          Authorization: `Bearer ${await getAccessToken()}`,
          ...buildHeaders(crypto.randomUUID(), operator),
        },
      },
    );

    if (response.status === 401) {
      cachedToken = null;
    }

    const body = await response.json().catch(() => null);

    if (!response.ok) {
      console.error('Statut Mobile Money : réponse inattendue', response.status, body);
      return 'en_attente';
    }

    const status = String(body?.status ?? '').toLowerCase();

    if (['completed', 'successful', 'success'].includes(status)) return 'valide';
    if (['failed', 'rejected', 'cancelled', 'expired'].includes(status)) return 'annule';
    return 'en_attente';
  } catch (error) {
    console.error('Interrogation du statut Mobile Money impossible', error);
    return 'en_attente';
  }
}