-- ============================================================
--  DamUp : suppression de mission par l'établissement (s21)
--  L'établissement peut supprimer ses missions (avec candidatures).
-- ============================================================

create or replace function public.supprimer_mission(p_mission uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_est_owner boolean;
begin
  -- seul le propriétaire (ou un admin) peut supprimer
  select exists (select 1 from public.missions where id = p_mission and etablissement_id = auth.uid())
    into v_est_owner;
  if not v_est_owner and not public.is_admin() then
    raise exception 'Mission introuvable ou suppression non autorisée.';
  end if;
  -- supprimer les candidatures liées, puis la mission
  delete from public.candidatures where mission_id = p_mission;
  delete from public.missions where id = p_mission;
end; $$;

grant execute on function public.supprimer_mission(uuid) to authenticated;
