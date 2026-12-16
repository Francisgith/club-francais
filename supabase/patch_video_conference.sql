-- ============================================================================
-- PATCH : VISIOCONFÉRENCE CLUB FRANÇAIS
-- À exécuter dans Supabase SQL Editor (après 1_INSTALLATION.sql + 2_CRON_ET_ADMIN.sql)
-- ============================================================================

-- 1. Table des réunions en visioconférence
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

-- 2. Demandes de participation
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

-- 3. Participants approuvés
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

-- 4. RLS
alter table public.video_meetings enable row level security;
alter table public.meeting_join_requests enable row level security;
alter table public.meeting_participants enable row level security;

-- Réunions : visible par tous les utilisateurs connectés actifs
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

-- Demandes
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

-- Participants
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

-- Realtime
do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'video_meetings', 'meeting_join_requests', 'meeting_participants'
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

-- Trigger updated_at
create or replace function public.set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

drop trigger if exists set_video_meetings_updated_at on public.video_meetings;
create trigger set_video_meetings_updated_at
  before update on public.video_meetings
  for each row execute procedure public.set_updated_at();

notify pgrst, 'reload schema';

-- FIN
