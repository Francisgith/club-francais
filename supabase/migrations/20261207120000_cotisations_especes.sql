-- ============================================================================
-- MIGRATION : COTISATIONS EN ESPÈCES (CLUB FRANÇAIS)
--   - Supprime la logique Mobile Money (Yas / MVola) de la table cotisations
--   - Ajoute methode, recu_par, date_paiement, numero_recu, note
--   - Garantit l'unicité (user_id, mois)
--   - Restreint les politiques RLS :
--       * Membre : lecture seule de ses propres cotisations
--       * Staff (responsable / admin) : lecture, insertion, mise à jour
--       * Admin uniquement : suppression (annulation d'une saisie erronée)
--   - Déclencheur BEFORE INSERT : recu_par = auth.uid(), date_paiement = now(),
--     génération automatique de numero_recu (ex: CF-2026-12-0001)
--   - Table push_tokens + cron pg_cron pour rappels push à partir du 20
--   - Entièrement idempotent
-- ============================================================================

-- 1. Fonction utilitaire is_staff() (responsable ou admin actif)
create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles
    where id = (select auth.uid())
      and role in ('responsable', 'admin')
      and statut = 'actif'
  );
$$;

-- 2. Suppression des anciennes politiques RLS dépendant des anciennes colonnes
-- 2. Suppression des anciennes politiques RLS (certaines dependent d'anciennes colonnes)
do $$
declare
  pol record;
begin
  for pol in
    select policyname
    from pg_policies
    where schemaname = 'public' and tablename = 'cotisations'
  loop
    execute format('drop policy if exists %I on public.cotisations', pol.policyname);
  end loop;
end $$;

-- 3. Mise à jour de la table public.cotisations
alter table public.cotisations
  drop constraint if exists cotisations_operateur_check;

alter table public.cotisations
  drop column if exists reference_transaction,
  drop column if exists numero_yas,
  drop column if exists operateur,
  drop column if exists derniere_tentative,
  drop column if exists derniere_verification;

alter table public.cotisations
  add column if not exists methode text not null default 'espece',
  add column if not exists recu_par uuid references public.profiles(id) on delete set null,
  add column if not exists date_paiement timestamptz,
  add column if not exists numero_recu text,
  add column if not exists note text;

-- S'assurer que la FK recu_par -> profiles(id) existe (nom attendu par PostgREST)
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.cotisations'::regclass
      and conname = 'cotisations_recu_par_fkey'
  ) then
    alter table public.cotisations
      add constraint cotisations_recu_par_fkey
      foreign key (recu_par) references public.profiles(id) on delete set null;
  end if;
end $$;

alter table public.cotisations
  alter column statut set default 'paye',
  alter column montant set default 1000,
  alter column date_paiement drop not null;

-- S'assurer que les éventuelles anciennes lignes ont une méthode valide
update public.cotisations
set methode = 'espece'
where methode is null or btrim(methode) = '' or methode <> 'espece';

-- Contrainte sur methode ('espece')
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.cotisations'::regclass
      and conname = 'cotisations_methode_check'
  ) then
    alter table public.cotisations
      add constraint cotisations_methode_check
      check (methode in ('espece'));
  end if;
end $$;

-- Contrainte de format sur mois (AAAA-MM)
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.cotisations'::regclass
      and conname = 'cotisations_mois_format_check'
  ) then
    alter table public.cotisations
      add constraint cotisations_mois_format_check
      check (mois ~ '^\d{4}-(0[1-9]|1[0-2])$');
  end if;
end $$;

-- Contrainte unique (user_id, mois) pour interdire tout doublon
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.cotisations'::regclass
      and conname = 'unique_cotisation_user_mois'
  ) then
    alter table public.cotisations
      add constraint unique_cotisation_user_mois unique (user_id, mois);
  end if;
end $$;

-- Index utiles et unicité du numéro de reçu
create unique index if not exists cotisations_numero_recu_uidx
  on public.cotisations (numero_recu)
  where numero_recu is not null;

create index if not exists cotisations_user_mois_idx
  on public.cotisations (user_id, mois);

create index if not exists cotisations_mois_statut_idx
  on public.cotisations (mois, statut);

create index if not exists cotisations_recu_par_idx
  on public.cotisations (recu_par);

-- 3. Déclencheur à l'insertion : recu_par, date_paiement et numero_recu (CF-AAAA-MM-0001)
create or replace function public.handle_cotisation_before_insert()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_next_seq integer;
begin
  if auth.uid() is not null then
    new.recu_par := auth.uid();
    new.date_paiement := now();
  else
    new.date_paiement := coalesce(new.date_paiement, now());
  end if;

  new.methode := coalesce(nullif(btrim(new.methode), ''), 'espece');
  new.statut := coalesce(nullif(btrim(new.statut), ''), 'paye');
  new.montant := coalesce(new.montant, 1000);

  if new.numero_recu is null or btrim(new.numero_recu) = '' then
    perform pg_advisory_xact_lock(hashtext('cotisations_recu_' || new.mois));

    select coalesce(max((regexp_match(numero_recu, '-(\d+)$'))[1]::integer), 0) + 1
      into v_next_seq
    from public.cotisations
    where mois = new.mois
      and numero_recu like ('CF-' || new.mois || '-%');

    new.numero_recu := 'CF-' || new.mois || '-' || lpad(v_next_seq::text, 4, '0');
  end if;

  return new;
end;
$$;

drop trigger if exists tr_cotisations_before_insert on public.cotisations;
create trigger tr_cotisations_before_insert
  before insert on public.cotisations
  for each row
  execute function public.handle_cotisation_before_insert();

-- 4. RLS sur public.cotisations
alter table public.cotisations enable row level security;
alter table public.cotisations replica identity full;

create policy "cotisations_member_select"
  on public.cotisations for select
  to authenticated
  using (public.is_active_user() and user_id = (select auth.uid()));

create policy "cotisations_staff_select"
  on public.cotisations for select
  to authenticated
  using (public.is_active_user() and public.is_staff());

create policy "cotisations_staff_insert"
  on public.cotisations for insert
  to authenticated
  with check (public.is_active_user() and public.is_staff());

create policy "cotisations_staff_update"
  on public.cotisations for update
  to authenticated
  using (public.is_active_user() and public.is_staff())
  with check (public.is_active_user() and public.is_staff());

create policy "cotisations_admin_delete"
  on public.cotisations for delete
  to authenticated
  using (public.is_active_user() and public.is_admin());

-- Publication Realtime
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'cotisations'
  ) then
    execute 'alter publication supabase_realtime add table public.cotisations';
  end if;
end $$;

-- 5. Table push_tokens pour les notifications push Expo
create table if not exists public.push_tokens (
  id uuid default gen_random_uuid() primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  expo_push_token text not null,
  platform text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint unique_push_token_user_token unique (user_id, expo_push_token)
);

create index if not exists push_tokens_user_idx on public.push_tokens (user_id);

alter table public.push_tokens enable row level security;

drop policy if exists "push_tokens_select_own" on public.push_tokens;
create policy "push_tokens_select_own"
  on public.push_tokens for select
  to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "push_tokens_insert_own" on public.push_tokens;
create policy "push_tokens_insert_own"
  on public.push_tokens for insert
  to authenticated
  with check (user_id = (select auth.uid()));

drop policy if exists "push_tokens_update_own" on public.push_tokens;
create policy "push_tokens_update_own"
  on public.push_tokens for update
  to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists "push_tokens_delete_own" on public.push_tokens;
create policy "push_tokens_delete_own"
  on public.push_tokens for delete
  to authenticated
  using (user_id = (select auth.uid()));

-- 6. Cron pg_cron pour les rappels push à partir du 20 à 08h00 (05h00 UTC, Madagascar UTC+3)
create extension if not exists pg_cron with schema extensions;
create extension if not exists pg_net  with schema extensions;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'cotisation-monthly-reminders') then
    perform cron.unschedule('cotisation-monthly-reminders');
  end if;
end $$;

select cron.schedule(
  'cotisation-monthly-reminders',
  '0 5 20-31 * *',
  $$
    select net.http_post(
      url := 'https://lreladahmfzcvleiupcz.supabase.co/functions/v1/send-cotisation-reminders',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'apikey', 'sb_publishable_ffMEJ0qtnX5ln2D45G4z4A_caOyEEIG'
      ),
      body := '{}'::jsonb
    ) as request_id;
  $$
);

notify pgrst, 'reload schema';
