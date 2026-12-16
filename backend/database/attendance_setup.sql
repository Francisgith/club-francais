-- Nettoyage et sécurisation de la table attendance (Supabase)
-- À exécuter manuellement dans Supabase (SQL Editor).

-- 1. Suppression des doublons (même member_id et même session_date), on garde une ligne.
DELETE FROM attendance a
USING attendance b
WHERE a.ctid < b.ctid
  AND a.member_id = b.member_id
  AND a.session_date = b.session_date;

-- 2. Contrainte unique requise par upsert (onConflict).
ALTER TABLE attendance
  DROP CONSTRAINT IF EXISTS attendance_member_date_unique;
ALTER TABLE attendance
  ADD CONSTRAINT attendance_member_date_unique UNIQUE (member_id, session_date);

-- 3. Fonction is_staff() : vérifie que l'utilisateur connecté est responsable ou admin.
CREATE OR REPLACE FUNCTION is_staff()
RETURNS boolean
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM profiles
    WHERE id = auth.uid()
      AND role IN ('responsable', 'admin')
  );
$$;

-- 4. Activation de RLS sur attendance.
ALTER TABLE attendance ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS attendance_read ON attendance;
CREATE POLICY attendance_read
  ON attendance
  FOR SELECT
  USING (is_staff() OR member_id = auth.uid());

DROP POLICY IF EXISTS attendance_write ON attendance;
CREATE POLICY attendance_write
  ON attendance
  FOR ALL
  USING (is_staff())
  WITH CHECK (is_staff());

-- 5. Vue de statistiques avec security_invoker = true.
DROP VIEW IF EXISTS member_presence_counts;
CREATE VIEW member_presence_counts
WITH (security_invoker = true) AS
SELECT
  member_id,
  COUNT(*) FILTER (WHERE present) AS presences,
  COUNT(*) AS seances
FROM attendance
GROUP BY member_id;
NODE