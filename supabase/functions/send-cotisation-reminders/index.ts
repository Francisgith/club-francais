import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const MONTH_NAMES_FR = [
  'Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin',
  'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre',
];

const EXPO_PUSH_URL = 'https://exp.host/--/api/v2/push/send';
const BATCH_SIZE = 100;

function getMadagascarDateParts(date = new Date()) {
  const formatter = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Indian/Antananarivo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  });
  const parts = formatter.formatToParts(date);
  const year = parts.find((p) => p.type === 'year')?.value ?? String(date.getUTCFullYear());
  const month = parts.find((p) => p.type === 'month')?.value ?? String(date.getUTCMonth() + 1).padStart(2, '0');
  const day = parseInt(parts.find((p) => p.type === 'day')?.value ?? String(date.getUTCDate()), 10);

  const monthIndex = parseInt(month, 10) - 1;
  const monthLabel = `${MONTH_NAMES_FR[monthIndex] ?? month} ${year}`;

  return {
    year,
    month,
    day,
    monthKey: `${year}-${month}`,
    monthLabel,
  };
}

function chunkArray<T>(items: T[], size: number): T[][] {
  const chunks: T[][] = [];
  for (let i = 0; i < items.length; i += size) {
    chunks.push(items.slice(i, i + size));
  }
  return chunks;
}

Deno.serve(async (req: Request) => {
  // Vérification service-to-service (pg_net / cron)
  const providedKey = req.headers.get('apikey') ?? '';
  const authHeader = req.headers.get('Authorization') ?? '';
  const bearerToken = authHeader.replace(/^Bearer\s+/i, '').trim();

  const acceptedKeys = new Set(
    [
      Deno.env.get('SUPABASE_ANON_KEY'),
      Deno.env.get('SUPABASE_PUBLISHABLE_KEY'),
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
    ].filter((k): k is string => Boolean(k)),
  );

  const isAuthorized =
    (providedKey && acceptedKeys.has(providedKey)) ||
    (bearerToken && acceptedKeys.has(bearerToken));

  if (!isAuthorized) {
    return new Response(JSON.stringify({ error: 'Unauthorized' }), {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  try {
    const SUPABASE_URL = Deno.env.get('SUPABASE_URL');
    const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');

    if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
      return new Response(
        JSON.stringify({ error: 'Supabase configuration manquante (URL ou SERVICE_ROLE_KEY)' }),
        { status: 500, headers: { 'Content-Type': 'application/json' } },
      );
    }

    let body: { force?: boolean } = {};
    try {
      body = await req.json();
    } catch (_) {
      body = {};
    }

    const { day, monthKey, monthLabel } = getMadagascarDateParts();

    if (day < 20 && !body?.force) {
      return new Response(
        JSON.stringify({
          ok: true,
          skipped: true,
          reason: `Jour ${day} < 20 : aucun rappel à envoyer aujourd'hui.`,
          monthKey,
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );
    }

    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // 1. Membres actifs (role = 'membre')
    const { data: activeMembers, error: membersErr } = await supabase
      .from('profiles')
      .select('id')
      .eq('statut', 'actif')
      .eq('role', 'membre');

    if (membersErr) throw membersErr;

    const activeIds = (activeMembers ?? []).map((m: { id: string }) => m.id);
    if (activeIds.length === 0) {
      return new Response(
        JSON.stringify({ ok: true, sent: 0, monthKey }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );
    }

    // 2. Membres ayant déjà payé ce mois
    const { data: paidRows, error: paidErr } = await supabase
      .from('cotisations')
      .select('user_id')
      .eq('mois', monthKey)
      .eq('statut', 'paye');

    if (paidErr) throw paidErr;

    const paidSet = new Set((paidRows ?? []).map((r: { user_id: string }) => r.user_id));
    const unpaidIds = activeIds.filter((id: string) => !paidSet.has(id));

    if (unpaidIds.length === 0) {
      return new Response(
        JSON.stringify({ ok: true, sent: 0, unpaidMembers: 0, monthKey }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );
    }

    // 3. Récupération des jetons Expo Push des membres non à jour
    const { data: tokenRows, error: tokensErr } = await supabase
      .from('push_tokens')
      .select('id, user_id, expo_push_token')
      .in('user_id', unpaidIds);

    if (tokensErr) throw tokensErr;

    const validTokens = (tokenRows ?? []).filter(
      (t: { expo_push_token: string }) =>
        typeof t.expo_push_token === 'string' &&
        (t.expo_push_token.startsWith('ExponentPushToken[') ||
          t.expo_push_token.startsWith('ExpoPushToken['))
    );

    if (validTokens.length === 0) {
      return new Response(
        JSON.stringify({ ok: true, sent: 0, unpaidMembers: unpaidIds.length, monthKey }),
        { status: 200, headers: { 'Content-Type': 'application/json' } },
      );
    }

    // 4. Envoi par lots via Expo Push API (aucun lien de paiement)
    const messages = validTokens.map((t: { expo_push_token: string }) => ({
      to: t.expo_push_token,
      sound: 'default',
      title: `Cotisation de ${monthLabel}`,
      body: "Pensez à remettre vos 1 000 Ar en espèces à un responsable ou à l'administrateur.",
      data: {
        type: 'cotisation_reminder',
        monthKey,
      },
      channelId: 'cotisations',
    }));

    let sentCount = 0;
    const invalidTokenIds: string[] = [];

    for (const batch of chunkArray(messages, BATCH_SIZE)) {
      const response = await fetch(EXPO_PUSH_URL, {
        method: 'POST',
        headers: {
          Accept: 'application/json',
          'Accept-Encoding': 'gzip, deflate',
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(batch),
      });

      const resJson = await response.json().catch(() => null);
      if (response.ok && Array.isArray(resJson?.data)) {
        resJson.data.forEach((ticket: { status?: string; details?: { error?: string } }, idx: number) => {
          if (ticket?.status === 'ok') {
            sentCount += 1;
          } else if (ticket?.details?.error === 'DeviceNotRegistered') {
            const globalIdx = messages.indexOf(batch[idx]);
            if (globalIdx >= 0 && validTokens[globalIdx]?.id) {
              invalidTokenIds.push(validTokens[globalIdx].id);
            }
          }
        });
      }
    }

    // 5. Nettoyage des jetons expirés
    if (invalidTokenIds.length > 0) {
      await supabase.from('push_tokens').delete().in('id', invalidTokenIds);
    }

    return new Response(
      JSON.stringify({
        ok: true,
        monthKey,
        unpaidMembers: unpaidIds.length,
        tokensTargeted: validTokens.length,
        sent: sentCount,
        cleanedTokens: invalidTokenIds.length,
      }),
      { status: 200, headers: { 'Content-Type': 'application/json' } },
    );
  } catch (err) {
    console.error('send-cotisation-reminders error:', err);
    return new Response(
      JSON.stringify({ error: (err as Error)?.message ?? 'Erreur interne' }),
      { status: 500, headers: { 'Content-Type': 'application/json' } },
    );
  }
});
