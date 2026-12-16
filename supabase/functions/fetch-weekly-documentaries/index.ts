import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const DOMAIN_KEYWORDS: Record<string, string> = {
  politique: 'documentaire politique analyse france societe',
  environnement: 'documentaire environnement climat ecologie nature',
  education: 'documentaire education apprentissage universite pedagogie',
  sport: 'documentaire sport athlete legende histoire sport',
  faits_divers: 'documentaire faits divers enquete police justice',
  economique: 'documentaire economie finance marche travail entreprise',
};

// Calcul du numéro de semaine ISO (ex: "2026-W41")
function getISOWeekString(date: Date = new Date()): string {
  const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()));
  const dayNum = d.getUTCDay() || 7;
  d.setUTCDate(d.getUTCDate() + 4 - dayNum);
  const yearStart = new Date(Date.UTC(d.getUTCFullYear(), 0, 1));
  const weekNo = Math.ceil((((d.getTime() - yearStart.getTime()) / 86400000) + 1) / 7);
  return `${d.getUTCFullYear()}-W${String(weekNo).padStart(2, '0')}`;
}

// YouTube renvoie les titres échappés (ex: "l&#39;homme") : on les décode.
function decodeHtmlEntities(text: string): string {
  const named: Record<string, string> = {
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': "'",
    '&apos;': "'",
  };
  return text
    .replace(/&(amp|lt|gt|quot|#39|apos);/g, (m) => named[m] ?? m)
    .replace(/&#(\d+);/g, (_, code) => String.fromCharCode(Number(code)));
}

Deno.serve(async (req: Request) => {
  // --- Authentification service-to-service (cron / pg_net) -----------------
  // `verify_jwt` est désactivé pour cette fonction (voir supabase/config.toml)
  // car les nouvelles clés Supabase (`sb_secret_…` / `sb_publishable_…`) ne
  // sont pas des JWT. On valide donc l'en-tête `apikey` nous-mêmes, comme le
  // ferait Supabase avec `auth: 'publishable'` ou `auth: 'secret'`.
  const providedKey = req.headers.get('apikey') ?? '';
  const acceptedKeys = new Set(
    [
      Deno.env.get('SUPABASE_ANON_KEY'),
      Deno.env.get('SUPABASE_PUBLISHABLE_KEY'),
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
    ].filter((k): k is string => Boolean(k))
  );
  if (!providedKey || !acceptedKeys.has(providedKey)) {
    return new Response(JSON.stringify({ error: 'Unauthorized' }), {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
    });
  }
  // -------------------------------------------------------------------------

  try {
    const YOUTUBE_API_KEY = Deno.env.get('YOUTUBE_API_KEY');
    const SUPABASE_URL = Deno.env.get('SUPABASE_URL');
    const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');

    if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
      return new Response(
        JSON.stringify({ error: 'Supabase configuration manquante (URL ou SERVICE_ROLE_KEY)' }),
        { status: 500, headers: { 'Content-Type': 'application/json' } }
      );
    }

    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const currentWeek = getISOWeekString();

    // 1. Récupérer les chaînes fiables actives (channels_whitelist)
    const { data: whitelistData, error: wlError } = await supabase
      .from('channels_whitelist')
      .select('channel_id, channel_name')
      .eq('active', true);

    if (wlError) {
      throw new Error(`Erreur récupération whitelist: ${wlError.message}`);
    }

    const allowedChannelsMap = new Map<string, string>();
    (whitelistData || []).forEach((c: { channel_id: string; channel_name: string }) => {
      allowedChannelsMap.set(c.channel_id, c.channel_name);
    });

    // 2. Récupérer la liste des vidéos déjà enregistrées dans les semaines passées (pas de doublon)
    const { data: existingDocs } = await supabase
      .from('documentaries')
      .select('youtube_video_id, domaine, titre, lien, miniature, channel_name');

    const usedVideoIds = new Set<string>();
    (existingDocs || []).forEach((d: { youtube_video_id: string }) => {
      if (d.youtube_video_id) usedVideoIds.add(d.youtube_video_id);
    });

    const domains = ['politique', 'environnement', 'education', 'sport', 'faits_divers', 'economique'];
    const results = [];

    for (const domaine of domains) {
      // Vérifier si un documentaire existe déjà pour cette semaine et ce domaine
      const { data: alreadyCurrentWeek } = await supabase
        .from('documentaries')
        .select('id')
        .eq('domaine', domaine)
        .eq('semaine', currentWeek)
        .limit(1);

      if (alreadyCurrentWeek && alreadyCurrentWeek.length > 0) {
        results.push({ domaine, status: 'already_exists_for_week', semaine: currentWeek });
        continue;
      }

      let selectedDoc = null;

      // 3. Recherche sur YouTube Data API v3 si clé disponible
      if (YOUTUBE_API_KEY) {
        try {
          const query = DOMAIN_KEYWORDS[domaine] || `documentaire ${domaine}`;
          const searchUrl = `https://www.googleapis.com/youtube/v3/search?part=snippet&type=video&videoDuration=long&relevanceLanguage=fr&videoEmbeddable=true&q=${encodeURIComponent(query)}&maxResults=25&key=${YOUTUBE_API_KEY}`;

          const res = await fetch(searchUrl);
          const searchData = await res.json();

          if (searchData.items && Array.isArray(searchData.items)) {
            for (const item of searchData.items) {
              const videoId = item.id?.videoId;
              const channelId = item.snippet?.channelId;

              if (!videoId || !channelId) continue;

              // Filtre chaîne whitelist (fiabilité garantie)
              if (allowedChannelsMap.size > 0 && !allowedChannelsMap.has(channelId)) {
                continue;
              }

              // Filtre anti-doublon semaines précédentes
              if (usedVideoIds.has(videoId)) {
                continue;
              }

              // Vérification d'intégration et disponibilité (videos endpoint)
              const videoDetailsUrl = `https://www.googleapis.com/youtube/v3/videos?part=status,snippet&id=${videoId}&key=${YOUTUBE_API_KEY}`;
              const vRes = await fetch(videoDetailsUrl);
              const vData = await vRes.json();
              const vItem = vData.items?.[0];

              if (!vItem || !vItem.status?.embeddable || vItem.status?.privacyStatus !== 'public') {
                continue;
              }

              // Vidéo valide trouvée !
              selectedDoc = {
                domaine,
                titre: decodeHtmlEntities(item.snippet.title),
                lien: `https://www.youtube.com/watch?v=${videoId}`,
                miniature: item.snippet.thumbnails?.high?.url || item.snippet.thumbnails?.default?.url,
                semaine: currentWeek,
                youtube_video_id: videoId,
                channel_name: decodeHtmlEntities(allowedChannelsMap.get(channelId) || item.snippet.channelTitle),
              };

              usedVideoIds.add(videoId);
              break;
            }
          }
        } catch (ytErr) {
          console.warn(`Erreur recherche YouTube pour ${domaine}:`, ytErr);
        }
      }

      // 4. RÈGLE 13 : Secours (Fallback) si aucun résultat YouTube nouveau ou valide
      // Garde le documentaire de la semaine précédente au lieu de planter
      if (!selectedDoc) {
        const { data: previousDoc } = await supabase
          .from('documentaries')
          .select('*')
          .eq('domaine', domaine)
          .order('created_at', { ascending: false })
          .limit(1)
          .maybeSingle();

        if (previousDoc) {
          selectedDoc = {
            domaine,
            titre: previousDoc.titre,
            lien: previousDoc.lien,
            miniature: previousDoc.miniature,
            semaine: currentWeek,
            youtube_video_id: previousDoc.youtube_video_id,
            channel_name: previousDoc.channel_name,
          };
        } else {
          // Vidéo de démonstration éducative de secours par défaut si la base est neuve
          selectedDoc = {
            domaine,
            titre: `Documentaire ${domaine.charAt(0).toUpperCase() + domaine.slice(1)} de la semaine`,
            lien: 'https://www.youtube.com/watch?v=aqz-KE-bpKQ',
            miniature: 'https://img.youtube.com/vi/aqz-KE-bpKQ/hqdefault.jpg',
            semaine: currentWeek,
            youtube_video_id: 'aqz-KE-bpKQ',
            channel_name: 'Club Français Docs',
          };
        }
      }

      // 5. Enregistrement dans la table documentaries
      const { data: inserted, error: insertError } = await supabase
        .from('documentaries')
        .insert(selectedDoc)
        .select()
        .single();

      if (insertError) {
        results.push({ domaine, status: 'error', error: insertError.message });
      } else {
        results.push({ domaine, status: 'success', doc: inserted });
      }
    }

    return new Response(
      JSON.stringify({ success: true, semaine: currentWeek, results }),
      { headers: { 'Content-Type': 'application/json' } }
    );
  } catch (error: any) {
    return new Response(
      JSON.stringify({ success: false, error: error.message || 'Erreur interne' }),
      { status: 500, headers: { 'Content-Type': 'application/json' } }
    );
  }
});
