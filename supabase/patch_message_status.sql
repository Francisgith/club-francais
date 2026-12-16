-- ============================================================================
-- PATCH : ACCUSÉS DE RÉCEPTION + PRÉSENCE (style WhatsApp)
-- À exécuter dans Supabase SQL Editor
-- ============================================================================

-- 1. Accusés de réception (1 ligne par destinataire et par message)
create table if not exists public.message_receipts (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  delivered_at timestamptz,
  read_at timestamptz,
  primary key (message_id, user_id)
);

create index if not exists message_receipts_message_idx on public.message_receipts(message_id);
create index if not exists message_receipts_user_idx on public.message_receipts(user_id);

-- 2. Dernière activité du membre (en ligne / hors ligne)
alter table public.profiles add column if not exists last_seen_at timestamptz;

-- 3. RLS
alter table public.message_receipts enable row level security;

drop policy if exists "Accuses lecture participants" on public.message_receipts;
create policy "Accuses lecture participants"
  on public.message_receipts for select
  to authenticated
  using (
    public.is_active_user() and exists (
      select 1 from public.messages m
      where m.id = message_receipts.message_id
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

drop policy if exists "Accuses creation soi-meme" on public.message_receipts;
create policy "Accuses creation soi-meme"
  on public.message_receipts for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists "Accuses mise a jour soi-meme" on public.message_receipts;
create policy "Accuses mise a jour soi-meme"
  on public.message_receipts for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- 4. Realtime
do $$
declare
  tbl text;
begin
  foreach tbl in array array['message_receipts']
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

-- 5. Replica identity (événements realtime UPDATE/DELETE complets)
alter table public.message_receipts replica identity full;

notify pgrst, 'reload schema';

-- FIN
