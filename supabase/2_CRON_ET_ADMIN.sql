-- ============================================================================
-- CLUB FRANÇAIS — FICHIER 2/2 : CRON + COMPTE ADMINISTRATEUR
--   À exécuter APRÈS le fichier 1 (1_INSTALLATION.sql).
--   Idempotent : peut être relancé sans risque.
-- ============================================================================


-- ============================================================================
-- PARTIE A — COMPTE ADMINISTRATEUR
--   ⚠️  MODIFIE l'e-mail et le mot de passe ci-dessous AVANT d'exécuter.
--   Le compte est créé confirmé, avec role='admin' et statut='actif'.
-- ============================================================================

do $$
declare
  v_email    text := 'admin.clubfrancais@gmail.com';
  v_password text := 'ChangeMoi123!';
  v_nom      text := 'Club';
  v_prenom   text := 'Admin';
  v_uid      uuid;
begin
  -- Déjà présent ? On réutilise l'identifiant existant.
  select id into v_uid from auth.users where email = v_email;

  if v_uid is null then
    v_uid := gen_random_uuid();

    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, created_at, updated_at,
      raw_app_meta_data, raw_user_meta_data,
      confirmation_token, recovery_token, email_change_token_new, email_change
    ) values (
      '00000000-0000-0000-0000-000000000000',
      v_uid, 'authenticated', 'authenticated', v_email,
      crypt(v_password, gen_salt('bf')),
      now(), now(), now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      jsonb_build_object('nom', v_nom, 'prenom', v_prenom),
      '', '', '', ''
    );

    insert into auth.identities (
      id, user_id, provider_id, identity_data, provider,
      last_sign_in_at, created_at, updated_at
    ) values (
      gen_random_uuid(), v_uid, v_uid::text,
      jsonb_build_object('sub', v_uid::text, 'email', v_email),
      'email', now(), now(), now()
    );
  end if;

  -- Le trigger a pu créer un profil « en_attente » : on force le rôle admin.
  insert into public.profiles (id, nom, prenom, role, role_demande, statut)
  values (v_uid, v_nom, v_prenom, 'admin', 'membre', 'actif')
  on conflict (id) do update
    set role = 'admin', statut = 'actif', updated_at = now();

  raise notice 'Compte administrateur prêt : %', v_email;
end $$;


-- ============================================================================
-- PARTIE B — PLANIFICATION DU CRON DES DOCUMENTAIRES
--   Appelle l'Edge Function fetch-weekly-documentaries tous les jours à
--   00:30 UTC. La fonction est idempotente : elle ne réinsère pas la semaine
--   déjà présente, donc aucun risque de doublon.
--
--   PRÉREQUIS (à faire une fois, dans un terminal) :
--     npx supabase secrets set YOUTUBE_API_KEY=<clé Google> --project-ref lreladahmfzcvleiupcz
--     npx supabase functions deploy fetch-weekly-documentaries --project-ref lreladahmfzcvleiupcz
-- ============================================================================

create extension if not exists pg_cron with schema extensions;
create extension if not exists pg_net  with schema extensions;

select cron.schedule(
  'weekly-documentaries-fetch',
  '30 0 * * *',
  $$
    select net.http_post(
      url := 'https://lreladahmfzcvleiupcz.supabase.co/functions/v1/fetch-weekly-documentaries',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'apikey', 'sb_publishable_ffMEJ0qtnX5ln2D45G4z4A_caOyEEIG'
      ),
      body := '{}'::jsonb
    ) as request_id;
  $$
);


-- ============================================================================
-- VÉRIFICATIONS (à décommenter au besoin)
-- ============================================================================

-- Le cron est-il planifié ?
-- select jobid, schedule, command from cron.job where jobname = 'weekly-documentaries-fetch';

-- L'admin existe-t-il ?
-- select id, nom, prenom, role, statut from public.profiles where role = 'admin';

-- Test immédiat de la fonction (remplace l'attente du cron) :
-- select net.http_post(
--   url := 'https://lreladahmfzcvleiupcz.supabase.co/functions/v1/fetch-weekly-documentaries',
--   headers := jsonb_build_object(
--     'Content-Type', 'application/json',
--     'apikey', 'sb_publishable_ffMEJ0qtnX5ln2D45G4z4A_caOyEEIG'
--   ),
--   body := '{}'::jsonb
-- ) as request_id;

-- Réponse renvoyée par le cron (attendu : status_code = 200) :
-- select status_code, error_msg, left(coalesce(content,''),200) as extrait, created
-- from net._http_response order by created desc limit 5;

-- Documentaires insérés :
-- select domaine, titre, semaine, channel_name from public.documentaries
-- order by created_at desc limit 20;


-- ============================================================================
-- ANNULATION du cron :
--   select cron.unschedule('weekly-documentaries-fetch');
-- ============================================================================
