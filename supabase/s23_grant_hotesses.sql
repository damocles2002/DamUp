-- ============================================================
--  DamUp : correction droits de lecture (s23)
--  La table hotesses n'avait plus le SELECT pour authenticated,
--  ce qui empêchait les établissements de voir les candidates.
-- ============================================================

grant select on public.hotesses to authenticated, anon;
