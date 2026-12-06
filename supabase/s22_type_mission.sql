-- ============================================================
--  DamUp : type de mission par créneau (s22)
--  Une mission peut avoir son propre type (restaurant/club),
--  indépendant du type de l'établissement.
-- ============================================================

alter table public.missions add column if not exists type text;

-- créneau 21h → restaurant ; créneau 23h30 → club
update public.missions set type = 'restaurant' where id = '8d843d6f-944f-4849-a9f6-6936b7c4a65f';
update public.missions set type = 'club' where id = 'd6c60ba9-a86e-44aa-84a3-8cf15f96caef';
