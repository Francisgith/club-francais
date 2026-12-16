-- ============================================================================
-- PATCH : COTISATIONS EN ESPÈCES (CLUB FRANÇAIS)
-- Ré-exporte la migration complète et idempotente.
-- ============================================================================

-- Voir supabase/migrations/20261207120000_cotisations_especes.sql
-- Vous pouvez exécuter directement le contenu de ce fichier dans Supabase SQL Editor.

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

-- Suppression des anciennes politiques RLS avant de supprimer les anciennes colonnes
drop policy if exists "Les membres enregistrent leur cotisation" on public.cotisations;
drop policy if exists "Les membres lisent leurs cotisations" on public.cotisations;
drop policy if exists "Le staff consulte toutes les cotisations" on public.cotisations;
drop policy if exists "Le staff gere les cotisations" on public.cotisations;
drop policy if exists "cotisations_member_select" on public.cotisations;
drop policy if exists "cotisations_staff_select" on public.cotisations;
drop policy if exists "cotisations_staff_insert" on public.cotisations;
drop policy if exists "cotisations_staff_update" on public.cotisations;
drop policy if exists "cotisations_admin_delete" on public.cotisations;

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

alter table public.cotisations
  alter column statut set default 'paye',
  alter column montant set default 1000,
  alter column date_paiement drop not null;

update public.cotisations
set methode = 'espece'
where methode is null or btrim(methode) = '' or methode <> 'espece';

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

create unique index if not exists cotisations_numero_recu_uidx
  on public.cotisations (numero_recu)
  where numero_recu is not null;

create index if not exists cotisations_user_mois_idx
  on public.cotisations (user_id, mois);

create index if not exists cotisations_mois_statut_idx
  on public.cotisations (mois, statut);

create index if not exists cotisations_recu_par_idx
  on public.cotisations (recu_par);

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

notify pgrst, 'reload schema';
