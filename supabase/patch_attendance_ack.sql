-- ============================================================================
-- PATCH : NOTIFICATION ET ACQUITTEMENT DES PRÉSENCES (CLUB FRANÇAIS)
-- À exécuter dans Supabase SQL Editor si nécessaire
-- ============================================================================

-- 1. Ajout des colonnes acknowledged_at, theme, phrase si manquantes
alter table public.attendance 
  add column if not exists acknowledged_at timestamptz,
  add column if not exists theme text,
  add column if not exists phrase text;

-- 2. Index pour accélérer la recherche des présences
create index if not exists attendance_ack_idx 
  on public.attendance(member_id, session_date, acknowledged_at);

-- 3. Autoriser les membres à acquitter (confirmer réception) de leur propre présence
drop policy if exists "attendance_member_update_ack" on public.attendance;
create policy "attendance_member_update_ack"
  on public.attendance
  for update
  to authenticated
  using (
    member_id = auth.uid() 
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('admin','responsable'))
  )
  with check (
    member_id = auth.uid() 
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('admin','responsable'))
  );

-- 3b. Un membre ne peut modifier QUE acknowledged_at sur sa propre présence.
--     (RLS ne sait pas restreindre par colonne : on utilise un trigger.)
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

-- 3c. Replica identity complète pour le temps réel
alter table public.attendance replica identity full;

-- 4. Publication Realtime pour l'envoi immédiat de notification aux membres
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'attendance'
  ) then
    execute 'alter publication supabase_realtime add table public.attendance';
  end if;
end $$;

notify pgrst, 'reload schema';
