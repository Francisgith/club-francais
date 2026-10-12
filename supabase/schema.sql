-- ============================================================================
-- SCHÉMA DE BASE DE DONNÉES SUPABASE - CLUB FRANÇAIS
-- Migration complète de Laravel vers Supabase
-- ============================================================================

-- 0. EXTENSIONS NÉCESSAIRES
create extension if not exists "uuid-ossp";
create extension if not exists "pgcrypto";

-- ============================================================================
-- 1. TABLE PROFILES (Liée à auth.users)
-- ============================================================================
create table if not exists public.profiles (
  id uuid references auth.users on delete cascade primary key,
  nom text not null default '',
  phone text,
  photo_url text,
  role text not null default 'membre' check (role in ('membre', 'responsable', 'admin')),
  role_demande text not null default 'membre' check (role_demande in ('membre', 'responsable')),
  statut text not null default 'en_attente' check (statut in ('en_attente', 'actif', 'refuse')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 2. TABLE VIDEO_LESSONS (Cours spécialisés sur la langue française)
-- ============================================================================
create table if not exists public.video_lessons (
  id uuid default gen_random_uuid() primary key,
  title text not null,
  description text,
  category text not null default 'Grammaire', -- 'Grammaire', 'Conjugaison', 'Vocabulaire', 'Éloquence', 'Orthographe', 'Littérature'
  level text not null default 'Tous niveaux',  -- 'Débutant', 'Intermédiaire', 'Avancé', 'Tous niveaux'
  video_url text not null,
  thumbnail_url text,
  duration text default '15 min',
  views_count integer not null default 0,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 3. TABLE ATTENDANCE (Appel et suivi des présences)
-- ============================================================================
create table if not exists public.attendance (
  id uuid default gen_random_uuid() primary key,
  member_id uuid not null references public.profiles(id) on delete cascade,
  session_date date not null default current_date,
  present boolean not null default true,
  recorded_by uuid references public.profiles(id) on delete set null,
  notes text,
  created_at timestamptz not null default now(),
  unique(member_id, session_date)
);

-- ============================================================================
-- 4. TABLE DISCUSSION_THEMES (Thèmes de discussion envoyés par responsable/admin)
-- ============================================================================
create table if not exists public.discussion_themes (
  id uuid default gen_random_uuid() primary key,
  title text not null,
  description text not null,
  week text, -- Ex: '2026-W41'
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ============================================================================
-- 5. TABLES DE CHAT REALTIME (Conversations & Messages)
-- ============================================================================
create table if not exists public.conversations (
  id uuid default gen_random_uuid() primary key,
  type text not null default 'direct' check (type in ('direct', 'group')),
  title text, -- Titre pour les groupes, nul pour les directs
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create table if not exists public.messages (
  id uuid default gen_random_uuid() primary key,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  content text not null,
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 6. TABLES DOCUMENTAIRES & LISTE BLANCHE DES CHAÎNES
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
  domaine text not null check (domaine in ('politique', 'environnement', 'education', 'sport', 'faits_divers')),
  titre text not null,
  lien text not null,
  miniature text,
  semaine text not null, -- Format ISO: 'YYYY-Wxx' (ex: '2026-W41')
  youtube_video_id text,
  channel_name text,
  created_at timestamptz not null default now()
);

-- ============================================================================
-- 7. FONCTIONS UTILITAIRES & SÉCURITÉ PL/PGSQL
-- ============================================================================

-- Obtenir le rôle d'un utilisateur
create or replace function public.get_user_role(u_id uuid)
returns text as $$
  select role from public.profiles where id = u_id;
$$ language sql stable security definer;

-- Vérifier si l'utilisateur courant est admin
create or replace function public.is_admin()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and statut = 'actif'
  );
$$ language sql stable security definer;

-- Vérifier si l'utilisateur courant est responsable
create or replace function public.is_responsable()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'responsable' and statut = 'actif'
  );
$$ language sql stable security definer;

-- Vérifier si l'utilisateur courant est membre validé actif
create or replace function public.is_active_user()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and statut = 'actif'
  );
$$ language sql stable security definer;

-- ============================================================================
-- 8. TRIGGER D'INSCRIPTION AUTOMATIQUE (PARTIE 2 : Règle 5)
-- Tout le monde crée son compte. Trigger force role='membre', statut='en_attente'
-- et enregistre le role_demande spécifié dans les métadonnées.
-- Personne ne peut s'attribuer un rôle élevé ou un statut actif directement.
-- ============================================================================
create or replace function public.handle_new_user()
returns trigger as $$
declare
  req_role text;
  req_nom text;
  req_phone text;
begin
  -- Extraction sécurisée depuis raw_user_meta_data
  req_role := coalesce(new.raw_user_meta_data ->> 'role_demande', 'membre');
  if req_role not in ('membre', 'responsable') then
    req_role := 'membre';
  end if;

  req_nom := coalesce(new.raw_user_meta_data ->> 'nom', '');
  req_phone := new.raw_user_meta_data ->> 'phone';

  insert into public.profiles (
    id,
    nom,
    phone,
    role,
    role_demande,
    statut,
    created_at,
    updated_at
  ) values (
    new.id,
    req_nom,
    req_phone,
    'membre',         -- Rôle initialement figé à membre
    req_role,         -- Rôle demandé ('membre' ou 'responsable')
    'en_attente',     -- Statut forcé en attente de validation
    now(),
    now()
  );
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- ============================================================================
-- 9. TRIGGER DE PROTECTION STRICTE DES RÔLES & STATUTS (PARTIE 2 : Règle 8)
-- Un utilisateur ne peut JAMAIS modifier son propre role ni son statut.
-- Seul l'admin peut tout valider/changer.
-- Le responsable peut seulement valider les comptes en attente avec role_demande='membre'.
-- ============================================================================
create or replace function public.protect_profile_fields()
returns trigger as $$
begin
  -- 1. Si l'appelant est un administrateur authentifié, toutes les modifications sont autorisées
  if public.is_admin() then
    new.updated_at := now();
    return new;
  end if;

  -- 2. Si l'appelant est un responsable :
  -- Il ne peut valider QUE les comptes ayant role_demande = 'membre'.
  -- Il NE PEUT PAS changer un rôle en responsable ou admin.
  if public.is_responsable() then
    if old.statut = 'en_attente' and old.role_demande = 'membre' then
      -- Autorisé à passer le statut à 'actif' ou 'refuse'
      if new.statut in ('actif', 'refuse') and new.role = 'membre' and new.role_demande = 'membre' then
        new.updated_at := now();
        return new;
      end if;
    end if;
    raise exception 'Action interdite : Le responsable ne peut valider que des membres simples.';
  end if;

  -- 3. Utilisateur standard (sur son propre profil) :
  -- Interdiction formelle de modifier son role, son role_demande ou son statut
  if (new.role is distinct from old.role) or 
     (new.statut is distinct from old.statut) or 
     (new.role_demande is distinct from old.role_demande) then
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
-- 10. ROW LEVEL SECURITY (RLS) POLICIES
-- ============================================================================

-- A. Activation du RLS sur toutes les tables
alter table public.profiles enable row level security;
alter table public.video_lessons enable row level security;
alter table public.attendance enable row level security;
alter table public.discussion_themes enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.channels_whitelist enable row level security;
alter table public.documentaries enable row level security;

-- ----------------------------------------------------------------------------
-- POLITIQUES : PROFILES
-- ----------------------------------------------------------------------------
-- Un utilisateur peut lire son propre profil (même en attente)
create policy "Lecture propre profil"
  on public.profiles for select
  using (auth.uid() = id);

-- Les utilisateurs actifs peuvent voir les profils des autres membres actifs
create policy "Membres actifs lisent profils actifs"
  on public.profiles for select
  using (public.is_active_user() and statut = 'actif');

-- Les administrateurs peuvent voir tous les profils (actifs, en attente, refusés)
create policy "Admin lit tous les profils"
  on public.profiles for select
  using (public.is_admin());

-- Les responsables peuvent lire tous les profils (pour l'appel et la validation)
create policy "Responsable lit profils"
  on public.profiles for select
  using (public.is_responsable());

-- Mise à jour : son propre profil OU responsable (sur membres simples) OU admin
create policy "Mise a jour profil autorisee"
  on public.profiles for update
  using (
    auth.uid() = id 
    or (public.is_responsable() and role_demande = 'membre') 
    or public.is_admin()
  );

-- Insertion bloquée directement (gérée exclusivement par le trigger auth.users)
create policy "Bloquer insert direct profiles"
  on public.profiles for insert
  with check (false);

-- ----------------------------------------------------------------------------
-- POLITIQUES : VIDEO_LESSONS (Cours de français)
-- ----------------------------------------------------------------------------
-- Tout utilisateur validé (membre, responsable, admin) peut consulter les cours
create policy "Utilisateurs actifs consultent les lecons"
  on public.video_lessons for select
  using (public.is_active_user());

-- Responsables et Admins peuvent ajouter des cours
create policy "Responsable et Admin ajoutent des lecons"
  on public.video_lessons for insert
  with check (public.is_responsable() or public.is_admin());

-- Responsables et Admins peuvent modifier des cours
create policy "Responsable et Admin modifient des lecons"
  on public.video_lessons for update
  using (public.is_responsable() or public.is_admin());

-- Responsables et Admins peuvent supprimer des cours
create policy "Responsable et Admin suppriment des lecons"
  on public.video_lessons for delete
  using (public.is_responsable() or public.is_admin());

-- ----------------------------------------------------------------------------
-- POLITIQUES : ATTENDANCE (Présences & Appel)
-- ----------------------------------------------------------------------------
-- Responsables et Admins ont accès complet aux présences
create policy "Staff gere l'appel"
  on public.attendance for all
  using (public.is_responsable() or public.is_admin());

-- Les membres actifs peuvent consulter leur propre assiduité
create policy "Membre consulte ses presences"
  on public.attendance for select
  using (public.is_active_user() and member_id = auth.uid());

-- ----------------------------------------------------------------------------
-- POLITIQUES : DISCUSSION_THEMES (Thèmes de discussion)
-- ----------------------------------------------------------------------------
-- Tout utilisateur actif peut lire les thèmes
create policy "Lecture des themes de discussion"
  on public.discussion_themes for select
  using (public.is_active_user());

-- Responsables et Admins peuvent créer et modifier les thèmes
create policy "Staff cree les themes"
  on public.discussion_themes for insert
  with check (public.is_responsable() or public.is_admin());

create policy "Staff modifie les themes"
  on public.discussion_themes for update
  using (public.is_responsable() or public.is_admin());

create policy "Staff supprime les themes"
  on public.discussion_themes for delete
  using (public.is_responsable() or public.is_admin());

-- ----------------------------------------------------------------------------
-- POLITIQUES : CONVERSATIONS & CHAT REALTIME
-- ----------------------------------------------------------------------------
-- Accès aux conversations dont l'utilisateur est membre
create policy "Lecture des conversations auxquelles on participe"
  on public.conversations for select
  using (
    public.is_active_user() and exists (
      select 1 from public.conversation_members
      where conversation_id = conversations.id and user_id = auth.uid()
    )
  );

create policy "Creation de conversation par membre actif"
  on public.conversations for insert
  with check (public.is_active_user());

-- Conversation_members
create policy "Lecture des membres d'une conversation"
  on public.conversation_members for select
  using (
    public.is_active_user() and exists (
      select 1 from public.conversation_members cm
      where cm.conversation_id = conversation_members.conversation_id and cm.user_id = auth.uid()
    )
  );

create policy "Ajout dans une conversation"
  on public.conversation_members for insert
  with check (public.is_active_user());

-- Messages
create policy "Lecture des messages d'une conversation suivie"
  on public.messages for select
  using (
    public.is_active_user() and exists (
      select 1 from public.conversation_members
      where conversation_id = messages.conversation_id and user_id = auth.uid()
    )
  );

create policy "Envoi d'un message"
  on public.messages for insert
  with check (
    public.is_active_user() and 
    sender_id = auth.uid() and 
    exists (
      select 1 from public.conversation_members
      where conversation_id = messages.conversation_id and user_id = auth.uid()
    )
  );

-- ----------------------------------------------------------------------------
-- POLITIQUES : DOCUMENTARIES & CHANNELS_WHITELIST
-- ----------------------------------------------------------------------------
-- Lecture ouverte à tous les membres actifs
create policy "Lecture documentaires"
  on public.documentaries for select
  using (public.is_active_user());

create policy "Lecture liste blanche chaines"
  on public.channels_whitelist for select
  using (public.is_active_user());

-- Seul l'admin ou le service_role (Edge function) peut insérer/modifier
create policy "Admin gere liste blanche chaines"
  on public.channels_whitelist for all
  using (public.is_admin());

create policy "Admin et Service Role inserent documentaires"
  on public.documentaries for insert
  with check (public.is_admin() or auth.jwt()->>'role' = 'service_role');

-- ============================================================================
-- 11. ACTIVATION SUPABASE REALTIME
-- ============================================================================
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;

alter publication supabase_realtime add table public.messages;
alter publication supabase_realtime add table public.conversations;
alter publication supabase_realtime add table public.profiles;
alter publication supabase_realtime add table public.discussion_themes;

-- ============================================================================
-- 12. DONNÉES INITIALES : LISTE BLANCHE DES CHAÎNES YOUTUBE (Fiables en français)
-- ============================================================================
insert into public.channels_whitelist (channel_id, channel_name, domaine, active)
values
  ('UCwI-JTX2rGSRvAoIVXVEhWG', 'ARTE', 'general', true),
  ('UC9Zf_Vw2Qv5Gj2H9mXo9Zqg', 'France TV Slash / Documentaires', 'general', true),
  ('UCYpRDne_pb_q7k8u9L3K-cw', 'Le Monde', 'politique', true),
  ('UCV_Hl_kL_i3rLw8v9Q0g4qA', 'INA Histoire', 'politique', true),
  ('UCAcAnMF0OrCtUep3Y4M-ZPw', 'HugoDécrypte - Grands Formats', 'politique', true),
  ('UCSKdvgq8net7Fk9yBqE43gw', 'Brut Documentaires', 'environnement', true),
  ('UCP46_MXP_WG_auH88Byf5KA', 'France Télévisions', 'education', true),
  ('UCkd0zU_N4sUqU1a0a5o3RZw', 'L''Équipe Documentaires', 'sport', true)
on conflict (channel_id) do nothing;

-- ============================================================================
-- 13. PLANIFICATION PG_CRON POUR L'EDGE FUNCTION (Hebdomadaire)
-- Note : À décommenter si pg_cron et pg_net sont activés sur votre projet Supabase.
-- ============================================================================
-- create extension if not exists pg_cron;
-- create extension if not exists pg_net;
-- 
-- select cron.schedule(
--   'weekly-documentaries-fetch',
--   '0 0 * * 1', -- Exécution chaque lundi à 00:00 UTC
--   $$
--   select net.http_post(
--     url := 'https://<VOTRE-PROJECT-REF>.supabase.co/functions/v1/fetch-weekly-documentaries',
--     headers := jsonb_build_object(
--       'Content-Type', 'application/json',
--       'Authorization', 'Bearer <VOTRE-SERVICE-ROLE-KEY>'
--     )
--   ) as request_id;
--   $$
-- );
