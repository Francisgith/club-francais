-- ============================================================================
-- CLUB FRANÇAIS — INSTALLATION COMPLÈTE DE LA BASE SUPABASE
--   Fichier 1/2. À exécuter UNE SEULE FOIS dans Supabase > SQL Editor.
--
--   ⚠️  EFFACE TOUT : tables, données, comptes. Repart de zéro.
--   Idempotent : peut être relancé sans risque (les tables sont recréées).
-- ============================================================================

-- ============================================================================
-- 0. RÉINITIALISATION DU SCHÉMA PUBLIC
-- ============================================================================
drop schema if exists public cascade;
create schema public;
grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to anon, authenticated, service_role;
grant all on all sequences in schema public to anon, authenticated, service_role;
grant all on all functions in schema public to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;

create extension if not exists "uuid-ossp";
create extension if not exists "pgcrypto";

-- ============================================================================
-- 1. PROFILES (liée à auth.users : un compte = un profil)
-- ============================================================================
create table if not exists public.profiles (
  id uuid references auth.users on delete cascade primary key,
  nom text not null default '',
  prenom text not null default '',
  phone text,
  photo_url text,
  role text not null default 'membre' check (role in ('membre', 'responsable', 'admin')),
  role_demande text not null default 'membre' check (role_demande in ('membre', 'responsable')),
  statut text not null default 'en_attente' check (statut in ('en_attente', 'actif', 'refuse')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Dernière activité du membre (en ligne / hors ligne) — accusés de réception
alter table public.profiles add column if not exists last_seen_at timestamptz;

-- ============================================================================
-- 2. VIDEO_LESSONS (cours de français)
-- ============================================================================
create table if not exists public.video_lessons (
  id uuid default gen_random_uuid() primary key,
  title text not null,
  description text,
  category text not null default 'Grammaire',
  level text not null default 'Tous niveaux',
  video_url text not null,
  thumbnail_url text,
  duration text default '15 min',
  views_count integer not null default 0,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 3. ATTENDANCE (appel et présences)
-- ============================================================================
create table if not exists public.attendance (
  id uuid default gen_random_uuid() primary key,
  member_id uuid not null references public.profiles(id) on delete cascade,
  session_date date not null default current_date,
  present boolean not null default true,
  recorded_by uuid references public.profiles(id) on delete set null,
  notes text,
  theme text,
  phrase text,
  acknowledged_at timestamptz,
  created_at timestamptz not null default now(),
  unique(member_id, session_date)
);

-- Colonnes ajoutées aux installations existantes (idempotent)
alter table public.attendance
  add column if not exists theme text,
  add column if not exists phrase text,
  add column if not exists acknowledged_at timestamptz;

create index if not exists attendance_ack_idx
  on public.attendance(member_id, session_date, acknowledged_at);

-- ============================================================================
-- 4. DISCUSSION_THEMES (thèmes de discussion de la semaine)
-- ============================================================================
create table if not exists public.discussion_themes (
  id uuid default gen_random_uuid() primary key,
  title text not null,
  description text not null,
  week text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 5. MESSAGERIE (conversations, membres, messages, réactions, masquages)
-- ============================================================================
create table if not exists public.conversations (
  id uuid default gen_random_uuid() primary key,
  type text not null default 'direct' check (type in ('direct', 'group')),
  title text,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  last_read_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create table if not exists public.messages (
  id uuid default gen_random_uuid() primary key,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  content text not null default '',
  attachment_url text,
  attachment_type text check (attachment_type is null or attachment_type in ('image', 'video', 'file', 'audio')),
  attachment_name text,
  attachment_size bigint,
  attachment_duration integer,
  reply_to_id uuid references public.messages(id) on delete set null,
  reply_preview text,
  reply_sender_name text,
  deleted_for_all boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji)
);

create table if not exists public.message_hidden (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

-- Accusés de réception (style WhatsApp) : distribution + lecture par destinataire
create table if not exists public.message_receipts (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  delivered_at timestamptz,
  read_at timestamptz,
  primary key (message_id, user_id)
);

create index if not exists message_receipts_message_idx on public.message_receipts(message_id);
create index if not exists message_receipts_user_idx on public.message_receipts(user_id);

-- ============================================================================
-- 6. DOCUMENTAIRES & LISTE BLANCHE DES CHAÎNES
-- ============================================================================
create table if not exists public.channels_whitelist (
  id uuid default gen_random_uuid() primary key,
  channel_id text not null unique,
  channel_name text not null,
  domaine text default 'general',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.documentaries (
  id uuid default gen_random_uuid() primary key,
  domaine text not null check (domaine in ('politique', 'environnement', 'education', 'sport', 'faits_divers', 'economique')),
  titre text not null,
  lien text not null,
  miniature text,
  semaine text not null,
  youtube_video_id text,
  channel_name text,
  created_at timestamptz not null default now()
);

create table if not exists public.documentary_schedules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  documentary_id uuid not null,
  day_of_week smallint not null check (day_of_week between 1 and 7),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint documentary_schedules_user_fk
    foreign key (user_id) references public.profiles(id) on delete cascade,
  constraint documentary_schedules_documentary_fk
    foreign key (documentary_id) references public.documentaries(id) on delete cascade,
  constraint documentary_schedules_unique
    unique (user_id, documentary_id, day_of_week)
);

create index if not exists documentary_schedules_user_idx
  on public.documentary_schedules (user_id);

-- ============================================================================
-- 7. COTISATIONS (1 000 Ar / mois en espèces, encaissées par le staff)
-- ============================================================================
create table if not exists public.cotisations (
  id uuid default gen_random_uuid() primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  mois varchar(7) not null check (mois ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  montant integer not null default 1000 check (montant = 1000),
  methode text not null default 'espece' check (methode in ('espece')),
  statut varchar(20) not null default 'paye' check (statut in ('paye', 'en_attente', 'echoue')),
  recu_par uuid references public.profiles(id) on delete set null,
  date_paiement timestamptz,
  numero_recu text,
  note text,
  created_at timestamptz not null default now(),
  constraint unique_cotisation_user_mois unique(user_id, mois)
);

create unique index if not exists cotisations_numero_recu_uidx
  on public.cotisations (numero_recu)
  where numero_recu is not null;

create index if not exists cotisations_user_mois_idx
  on public.cotisations (user_id, mois);

create index if not exists cotisations_mois_statut_idx
  on public.cotisations (mois, statut);

create index if not exists cotisations_recu_par_idx
  on public.cotisations (recu_par);

-- Tokens Expo Push pour les rappels mensuels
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

-- ============================================================================
-- 8. NOTES D'ÉCOUTE RADIO (notes personnelles)
-- ============================================================================
create table if not exists public.radio_notes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  content text not null,
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 9. FONCTIONS UTILITAIRES
-- ============================================================================
create or replace function public.get_user_role(u_id uuid)
returns text as $$
  select role from public.profiles where id = u_id;
$$ language sql stable security definer;

create or replace function public.is_admin()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and statut = 'actif'
  );
$$ language sql stable security definer;

create or replace function public.is_responsable()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'responsable' and statut = 'actif'
  );
$$ language sql stable security definer;

create or replace function public.is_staff()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role in ('responsable', 'admin') and statut = 'actif'
  );
$$ language sql stable security definer;

create or replace function public.is_active_user()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and statut = 'actif'
  );
$$ language sql stable security definer;

create or replace function public.is_conversation_member(c_id uuid, u_id uuid)
returns boolean as $$
  select exists (
    select 1 from public.conversation_members
    where conversation_id = c_id and user_id = u_id
  );
$$ language sql stable security definer;

-- Salon général partagé par tous (adhésion automatique)
create or replace function public.get_or_create_general_room()
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_room uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise';
  end if;

  select id into v_room
  from public.conversations
  where type = 'group' and title = 'Salon Général du Club'
  order by created_at
  limit 1;

  if v_room is null then
    insert into public.conversations (type, title, created_by)
    values ('group', 'Salon Général du Club', auth.uid())
    returning id into v_room;
  end if;

  insert into public.conversation_members (conversation_id, user_id)
  values (v_room, auth.uid())
  on conflict (conversation_id, user_id) do nothing;

  return v_room;
end;
$$;

-- Conversation directe unique entre l'appelant et un autre membre
create or replace function public.open_direct_room(p_other uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid  uuid := auth.uid();
  v_room uuid;
begin
  if v_uid is null then
    raise exception 'Authentification requise';
  end if;
  if p_other is null or p_other = v_uid then
    raise exception 'Destinataire invalide';
  end if;

  select c.id into v_room
  from public.conversations c
  where c.type = 'direct'
    and exists (select 1 from public.conversation_members m where m.conversation_id = c.id and m.user_id = v_uid)
    and exists (select 1 from public.conversation_members m where m.conversation_id = c.id and m.user_id = p_other)
  limit 1;

  if v_room is not null then
    return v_room;
  end if;

  insert into public.conversations (type, created_by)
  values ('direct', v_uid)
  returning id into v_room;

  insert into public.conversation_members (conversation_id, user_id)
  values (v_room, v_uid), (v_room, p_other)
  on conflict (conversation_id, user_id) do nothing;

  return v_room;
end;
$$;

-- Nombre de messages non lus par conversation
create or replace function public.unread_messages()
returns table(conversation_id uuid, unread bigint)
language sql
security definer
set search_path = public
stable
as $$
  select m.conversation_id, count(*)::bigint as unread
  from public.messages m
  join public.conversation_members cm
    on cm.conversation_id = m.conversation_id
   and cm.user_id = auth.uid()
  where m.sender_id <> auth.uid()
    and (cm.last_read_at is null or m.created_at > cm.last_read_at)
  group by m.conversation_id;
$$;

revoke all on function public.get_or_create_general_room() from public, anon;
revoke all on function public.open_direct_room(uuid) from public, anon;
revoke all on function public.unread_messages() from public, anon;
grant execute on function public.get_or_create_general_room() to authenticated;
grant execute on function public.open_direct_room(uuid) to authenticated;
grant execute on function public.unread_messages() to authenticated;

-- ============================================================================
-- 10. TRIGGER D'INSCRIPTION (= tout nouvel inscrit devient « en_attente »)
-- ============================================================================
create or replace function public.handle_new_user()
returns trigger as $$
declare
  req_role text;
  req_nom text;
  req_prenom text;
  req_phone text;
begin
  req_role := coalesce(new.raw_user_meta_data ->> 'role_demande', 'membre');
  if req_role not in ('membre', 'responsable') then
    req_role := 'membre';
  end if;

  req_nom := coalesce(new.raw_user_meta_data ->> 'nom', '');
  req_prenom := coalesce(new.raw_user_meta_data ->> 'prenom', '');
  req_phone := new.raw_user_meta_data ->> 'phone';

  insert into public.profiles (
    id, nom, prenom, phone, role, role_demande, statut, created_at, updated_at
  ) values (
    new.id, req_nom, req_prenom, req_phone,
    'membre', req_role, 'en_attente', now(), now()
  );
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- ============================================================================
-- 11. TRIGGER DE PROTECTION (nul ne peut s'auto-promouvoir)
-- ============================================================================
create or replace function public.protect_profile_fields()
returns trigger as $$
begin
  if auth.uid() is null
     or current_user in ('postgres', 'supabase_admin')
     or (auth.jwt()->>'role' = 'service_role') then
    new.updated_at := now();
    return new;
  end if;

  if public.is_admin() then
    new.updated_at := now();
    return new;
  end if;

  if public.is_responsable() then
    if old.statut = 'en_attente' and old.role_demande = 'membre' then
      if new.statut in ('actif', 'refuse') and new.role = 'membre' and new.role_demande = 'membre' then
        new.updated_at := now();
        return new;
      end if;
    end if;
    raise exception 'Action interdite : Le responsable ne peut valider que des membres simples.';
  end if;

  if (new.role is distinct from old.role)
     or (new.statut is distinct from old.statut)
     or (new.role_demande is distinct from old.role_demande) then
    raise exception 'Action interdite : Vous ne pouvez pas modifier votre rôle ou votre statut.';
  end if;

  new.updated_at := now();
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists tr_protect_profile_fields on public.profiles;
create trigger tr_protect_profile_fields
  before update on public.profiles
  for each row execute procedure public.protect_profile_fields();

-- ============================================================================
-- 12. ROW LEVEL SECURITY — ACTIVATION
-- ============================================================================
alter table public.profiles enable row level security;
alter table public.video_lessons enable row level security;
alter table public.attendance enable row level security;
alter table public.discussion_themes enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_reactions enable row level security;
alter table public.message_hidden enable row level security;
alter table public.message_receipts enable row level security;
alter table public.channels_whitelist enable row level security;
alter table public.documentaries enable row level security;
alter table public.documentary_schedules enable row level security;
alter table public.cotisations enable row level security;
alter table public.push_tokens enable row level security;
alter table public.radio_notes enable row level security;

-- REPLICA IDENTITY FULL : nécessaire pour que le temps réel transmette
-- correctement les suppressions de messages et cotisations.
alter table public.messages replica identity full;
alter table public.message_reactions replica identity full;
alter table public.message_receipts replica identity full;
alter table public.attendance replica identity full;
alter table public.cotisations replica identity full;

-- ============================================================================
-- 13. RLS — PROFILES
-- ============================================================================
create policy "Lecture propre profil"
  on public.profiles for select
  using (auth.uid() = id);

create policy "Membres actifs lisent profils actifs"
  on public.profiles for select
  using (public.is_active_user() and statut = 'actif');

create policy "Admin lit tous les profils"
  on public.profiles for select
  using (public.is_admin());

create policy "Responsable lit profils"
  on public.profiles for select
  using (public.is_responsable());

create policy "Mise a jour profil autorisee"
  on public.profiles for update
  using (
    auth.uid() = id
    or (public.is_responsable() and role_demande = 'membre')
    or public.is_admin()
  );

create policy "Bloquer insert direct profiles"
  on public.profiles for insert
  with check (false);

-- ============================================================================
-- 14. RLS — VIDEO_LESSONS
-- ============================================================================
create policy "Utilisateurs actifs consultent les lecons"
  on public.video_lessons for select
  using (public.is_active_user());

create policy "Responsable et Admin ajoutent des lecons"
  on public.video_lessons for insert
  with check (public.is_responsable() or public.is_admin());

create policy "Responsable et Admin modifient des lecons"
  on public.video_lessons for update
  using (public.is_responsable() or public.is_admin());

create policy "Responsable et Admin suppriment des lecons"
  on public.video_lessons for delete
  using (public.is_responsable() or public.is_admin());

-- ============================================================================
-- 15. RLS — ATTENDANCE
-- ============================================================================
create policy "Staff gere l'appel"
  on public.attendance for all
  using (public.is_responsable() or public.is_admin());

create policy "Membre consulte ses presences"
  on public.attendance for select
  using (public.is_active_user() and member_id = auth.uid());

create policy "Membre acquitte sa presence"
  on public.attendance for update
  to authenticated
  using (public.is_active_user() and member_id = auth.uid())
  with check (public.is_active_user() and member_id = auth.uid());

-- Un membre ne peut modifier que acknowledged_at de sa propre présence.
create or replace function public.guard_attendance_member_ack()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() = old.member_id
     and not (public.is_responsable() or public.is_admin()) then
    if new.id is distinct from old.id
       or new.member_id is distinct from old.member_id
       or new.session_date is distinct from old.session_date
       or new.present is distinct from old.present
       or new.recorded_by is distinct from old.recorded_by
       or new.notes is distinct from old.notes
       or new.theme is distinct from old.theme
       or new.phrase is distinct from old.phrase then
      raise exception 'Un membre ne peut modifier que acknowledged_at de sa présence.';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_guard_attendance_member_ack on public.attendance;
create trigger trg_guard_attendance_member_ack
  before update on public.attendance
  for each row execute function public.guard_attendance_member_ack();

-- ============================================================================
-- 16. RLS — DISCUSSION_THEMES
-- ============================================================================
create policy "Lecture des themes de discussion"
  on public.discussion_themes for select
  using (public.is_active_user());

create policy "Staff cree les themes"
  on public.discussion_themes for insert
  with check (public.is_responsable() or public.is_admin());

create policy "Staff modifie les themes"
  on public.discussion_themes for update
  using (public.is_responsable() or public.is_admin());

create policy "Staff supprime les themes"
  on public.discussion_themes for delete
  using (public.is_responsable() or public.is_admin());

-- ============================================================================
-- 17. RLS — MESSAGERIE
-- ============================================================================
create policy "Lecture des conversations auxquelles on participe"
  on public.conversations for select
  using (public.is_active_user() and public.is_conversation_member(id, auth.uid()));

create policy "Creation de conversation par membre actif"
  on public.conversations for insert
  with check (public.is_active_user());

create policy "Lecture des membres d'une conversation"
  on public.conversation_members for select
  using (
    public.is_active_user() and (
      user_id = auth.uid() or public.is_conversation_member(conversation_id, auth.uid())
    )
  );

create policy "Ajout dans une conversation"
  on public.conversation_members for insert
  with check (public.is_active_user());

create policy "Membre met a jour sa ligne de conversation"
  on public.conversation_members for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "Lecture des messages d'une conversation suivie"
  on public.messages for select
  using (public.is_active_user() and public.is_conversation_member(conversation_id, auth.uid()));

create policy "Envoi d'un message"
  on public.messages for insert
  with check (
    public.is_active_user()
    and sender_id = auth.uid()
    and public.is_conversation_member(conversation_id, auth.uid())
  );

create policy "Suppression de son message"
  on public.messages for delete
  using (
    public.is_active_user()
    and (sender_id = auth.uid() or public.is_admin() or public.is_responsable())
  );

create policy "Suppression douce de son message"
  on public.messages for update
  using (
    public.is_active_user()
    and (sender_id = auth.uid() or public.is_admin() or public.is_responsable())
  )
  with check (
    public.is_active_user()
    and (sender_id = auth.uid() or public.is_admin() or public.is_responsable())
  );

create policy "Lecture reactions d'une conversation"
  on public.message_reactions for select
  using (
    public.is_active_user() and exists (
      select 1 from public.messages m
      where m.id = message_id
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

create policy "Ajout d'une reaction"
  on public.message_reactions for insert
  with check (
    user_id = auth.uid() and exists (
      select 1 from public.messages m
      where m.id = message_id
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

create policy "Suppression de sa reaction"
  on public.message_reactions for delete
  using (user_id = auth.uid());

-- Accusés de réception (style WhatsApp)
create policy "Accuses lecture participants"
  on public.message_receipts for select
  using (
    public.is_active_user() and exists (
      select 1 from public.messages m
      where m.id = message_id
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

create policy "Accuses creation soi-meme"
  on public.message_receipts for insert
  with check (user_id = auth.uid());

create policy "Accuses mise a jour soi-meme"
  on public.message_receipts for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "Lecture de ses masquages"
  on public.message_hidden for select
  using (user_id = auth.uid());

create policy "Masquer un message"
  on public.message_hidden for insert
  with check (user_id = auth.uid());

create policy "Demasquer un message"
  on public.message_hidden for delete
  using (user_id = auth.uid());

-- ============================================================================
-- 18. RLS — DOCUMENTAIRES & CHAÎNES
-- ============================================================================
create policy "Lecture documentaires"
  on public.documentaries for select
  using (public.is_active_user());

create policy "Lecture liste blanche chaines"
  on public.channels_whitelist for select
  using (public.is_active_user());

create policy "Admin gere liste blanche chaines"
  on public.channels_whitelist for all
  using (public.is_admin());

create policy "Admin et Service Role inserent documentaires"
  on public.documentaries for insert
  with check (public.is_admin() or auth.jwt()->>'role' = 'service_role');

create policy "Lecture de son planning documentaires"
  on public.documentary_schedules for select
  using (user_id = auth.uid());

create policy "Ajout dans son planning documentaires"
  on public.documentary_schedules for insert
  with check (user_id = auth.uid());

create policy "Modification de son planning documentaires"
  on public.documentary_schedules for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "Suppression de son planning documentaires"
  on public.documentary_schedules for delete
  using (user_id = auth.uid());

-- ============================================================================
-- 19. RLS & TRIGGER — COTISATIONS (espèces uniquement) + PUSH TOKENS
-- ============================================================================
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
  for each row execute function public.handle_cotisation_before_insert();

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

create policy "push_tokens_select_own"
  on public.push_tokens for select
  to authenticated
  using (user_id = (select auth.uid()));

create policy "push_tokens_insert_own"
  on public.push_tokens for insert
  to authenticated
  with check (user_id = (select auth.uid()));

create policy "push_tokens_update_own"
  on public.push_tokens for update
  to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "push_tokens_delete_own"
  on public.push_tokens for delete
  to authenticated
  using (user_id = (select auth.uid()));

-- ============================================================================
-- 20. RLS — NOTES RADIO
-- ============================================================================
create policy "Lecture de ses notes radio"
  on public.radio_notes for select
  using (user_id = auth.uid());

create policy "Ajout d'une note radio"
  on public.radio_notes for insert
  with check (user_id = auth.uid());

create policy "Modification de sa note radio"
  on public.radio_notes for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy "Suppression de sa note radio"
  on public.radio_notes for delete
  using (user_id = auth.uid());

-- ============================================================================
-- 21. STOCKAGE — PIÈCES JOINTES DU CHAT
-- ============================================================================
insert into storage.buckets (id, name, public)
values ('chat-attachments', 'chat-attachments', true)
on conflict (id) do nothing;

drop policy if exists "Membres envoient pieces jointes" on storage.objects;
create policy "Membres envoient pieces jointes"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-attachments');

drop policy if exists "Membres lisent pieces jointes" on storage.objects;
create policy "Membres lisent pieces jointes"
  on storage.objects for select to authenticated
  using (bucket_id = 'chat-attachments');

drop policy if exists "Auteur supprime ses pieces jointes" on storage.objects;
create policy "Auteur supprime ses pieces jointes"
  on storage.objects for delete to authenticated
  using (bucket_id = 'chat-attachments' and owner_id = auth.uid()::text);

-- ============================================================================
-- 22. TEMPS RÉEL (Realtime) — messages, conversations, profils, vidéos, etc.
-- ============================================================================
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;

do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'messages', 'conversations', 'profiles', 'discussion_themes', 'cotisations',
    'video_lessons', 'documentaries', 'message_reactions', 'message_receipts',
    'attendance', 'video_meetings', 'meeting_join_requests', 'meeting_participants'
  ]
  loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = tbl
    ) then
      execute format('alter publication supabase_realtime add table public.%I', tbl);
    end if;
  end loop;
end $$;

-- ============================================================================
-- 22b. VISIOCONFÉRENCE (réunions en ligne + demandes d'autorisation)
-- ============================================================================

-- Réunions en visioconférence
create table if not exists public.video_meetings (
  id uuid primary key default gen_random_uuid(),
  theme_id uuid references public.discussion_themes(id) on delete set null,
  title text not null,
  description text,
  host_id uuid not null references public.profiles(id) on delete cascade,
  room_name text not null unique,
  status text not null default 'scheduled' check (status in ('scheduled','active','ended')),
  starts_at timestamptz,
  allow_online boolean not null default true,
  require_approval boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists video_meetings_status_idx on public.video_meetings(status);
create index if not exists video_meetings_host_idx on public.video_meetings(host_id);
create index if not exists video_meetings_theme_idx on public.video_meetings(theme_id);

-- Demandes de participation en ligne
create table if not exists public.meeting_join_requests (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.video_meetings(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  requested_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  note text,
  unique (meeting_id, user_id)
);

create index if not exists meeting_join_requests_meeting_idx on public.meeting_join_requests(meeting_id);
create index if not exists meeting_join_requests_user_idx on public.meeting_join_requests(user_id);
create index if not exists meeting_join_requests_status_idx on public.meeting_join_requests(status);

-- Participants approuvés
create table if not exists public.meeting_participants (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.video_meetings(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'participant' check (role in ('participant','speaker','moderator')),
  joined_at timestamptz not null default now(),
  unique (meeting_id, user_id)
);

create index if not exists meeting_participants_meeting_idx on public.meeting_participants(meeting_id);
create index if not exists meeting_participants_user_idx on public.meeting_participants(user_id);

alter table public.video_meetings enable row level security;
alter table public.meeting_join_requests enable row level security;
alter table public.meeting_participants enable row level security;

-- Réunions : visibles par tous les membres, gérables par le responsable/admin
drop policy if exists "video_meetings_select_active_or_managed" on public.video_meetings;
create policy "video_meetings_select_active_or_managed"
  on public.video_meetings for select
  to authenticated
  using (
    status in ('scheduled','active')
    or host_id = auth.uid()
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('admin','responsable'))
  );

drop policy if exists "video_meetings_insert_host" on public.video_meetings;
create policy "video_meetings_insert_host"
  on public.video_meetings for insert
  to authenticated
  with check (
    host_id = auth.uid()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('admin','responsable'))
  );

drop policy if exists "video_meetings_update_host" on public.video_meetings;
create policy "video_meetings_update_host"
  on public.video_meetings for update
  to authenticated
  using (
    host_id = auth.uid()
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
  )
  with check (
    host_id = auth.uid()
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
  );

drop policy if exists "video_meetings_delete_host" on public.video_meetings;
create policy "video_meetings_delete_host"
  on public.video_meetings for delete
  to authenticated
  using (
    host_id = auth.uid()
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
  );

-- Demandes : le membre voit les siennes, le responsable/admin voit celles de ses réunions
drop policy if exists "meeting_join_requests_select_own_or_host" on public.meeting_join_requests;
create policy "meeting_join_requests_select_own_or_host"
  on public.meeting_join_requests for select
  to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.video_meetings m
      where m.id = meeting_join_requests.meeting_id
        and (m.host_id = auth.uid() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'))
    )
  );

drop policy if exists "meeting_join_requests_insert_own" on public.meeting_join_requests;
create policy "meeting_join_requests_insert_own"
  on public.meeting_join_requests for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "meeting_join_requests_update_host" on public.meeting_join_requests;
create policy "meeting_join_requests_update_host"
  on public.meeting_join_requests for update
  to authenticated
  using (
    exists (
      select 1 from public.video_meetings m
      where m.id = meeting_join_requests.meeting_id
        and (m.host_id = auth.uid() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'))
    )
  )
  with check (
    exists (
      select 1 from public.video_meetings m
      where m.id = meeting_join_requests.meeting_id
        and (m.host_id = auth.uid() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'))
    )
  );

-- Participants : l'utilisateur voit les siens, le responsable/admin voit ceux de ses réunions
drop policy if exists "meeting_participants_select_approved_or_host" on public.meeting_participants;
create policy "meeting_participants_select_approved_or_host"
  on public.meeting_participants for select
  to authenticated
  using (
    user_id = auth.uid()
    or exists (
      select 1 from public.video_meetings m
      where m.id = meeting_participants.meeting_id
        and (m.host_id = auth.uid() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('admin','responsable')))
    )
  );

drop policy if exists "meeting_participants_insert_host" on public.meeting_participants;
create policy "meeting_participants_insert_host"
  on public.meeting_participants for insert
  to authenticated
  with check (
    exists (
      select 1 from public.video_meetings m
      where m.id = meeting_participants.meeting_id
        and (m.host_id = auth.uid() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'))
    )
  );

drop policy if exists "meeting_participants_delete_host" on public.meeting_participants;
create policy "meeting_participants_delete_host"
  on public.meeting_participants for delete
  to authenticated
  using (
    exists (
      select 1 from public.video_meetings m
      where m.id = meeting_participants.meeting_id
        and (m.host_id = auth.uid() or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'))
    )
  );

-- ============================================================================
-- 23. RECHARGE DU CACHE POSTGREST
-- ============================================================================
notify pgrst, 'reload schema';

-- ============================================================================
-- FIN. Étape suivante : exécuter le fichier 2 (cron_weekly_documentaries.sql)
--      puis créer le compte administrateur (voir fichier 2, section ADMIN).
-- ============================================================================
