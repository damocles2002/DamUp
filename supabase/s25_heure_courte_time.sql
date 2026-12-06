-- ============================================================
--  DamUp : surcharge heure_courte pour les heures « time » (s25)
--  Les notifications d'acceptation appellent heure_courte(heure_debut, langue)
--  où heure_debut est un `time` (sans timezone), mais la fonction
--  n'existait que pour `timestamptz`. Ajout de la surcharge manquante.
-- ============================================================

CREATE OR REPLACE FUNCTION public.heure_courte(p_t time without time zone, p_langue text)
 RETURNS text
 LANGUAGE sql
 STABLE
AS $function$
  select case p_langue
    when 'fr' then to_char(p_t, 'HH24"h"MI')
    else to_char(p_t, 'HH24:MI') end;
$function$;

grant execute on function public.heure_courte(time without time zone, text) to public, anon, authenticated, service_role;
