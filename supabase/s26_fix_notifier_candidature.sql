-- ============================================================
--  DamUp : correction notifier_candidature (s26)
--  `coalesce(articles_offerts, '')` était invalide : le champ est
--  un jsonb → il faut `'[]'::jsonb` (sinon erreur « invalid input
--  syntax for type json » à l'acceptation d'une candidate).
-- ============================================================

CREATE OR REPLACE FUNCTION public.notifier_candidature()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_lieu text;
  v_date_m date;
  v_langue text;
  v_m public.missions%rowtype;
begin
  if old.statut is not distinct from new.statut then return new; end if;

  if new.statut = 'acceptee' then
    select e.nom, m.date, coalesce(p.langue, 'fr') into v_lieu, v_date_m, v_langue
      from public.missions m
      join public.etablissements e on e.id = m.etablissement_id
      join public.profiles p on p.id = new.hotesse_id
     where m.id = new.mission_id;
    perform public.notifier_utilisateur(new.hotesse_id, 'notif.acceptee',
      jsonb_build_object('lieu', v_lieu, 'date', public.date_courte(v_date_m, v_langue),
                         'heure', public.heure_courte(new.confirme_a, v_langue)));
    select * into v_m from public.missions where id = new.mission_id;
    perform public.envoyer_mail('candidature_acceptee', new.hotesse_id,
      jsonb_build_object('nom_etablissement', v_lieu, 'titre_mission', v_m.titre,
        'date_mission', public.date_courte(v_date_m, v_langue),
        'horaires', public.heure_courte(v_m.heure_debut, v_langue) || ' - ' || public.heure_courte(v_m.heure_fin, v_langue),
        'adresse', coalesce(v_m.adresse, ''), 'avantages', coalesce(v_m.articles_offerts, '[]'::jsonb),
        'lien', 'https://damup.fr/hotesse.html'));
  elsif new.statut = 'refusee' then
    select e.nom, m.date, coalesce(p.langue, 'fr') into v_lieu, v_date_m, v_langue
      from public.missions m
      join public.etablissements e on e.id = m.etablissement_id
      join public.profiles p on p.id = new.hotesse_id
     where m.id = new.mission_id;
    perform public.notifier_utilisateur(new.hotesse_id, 'notif.refusee',
      jsonb_build_object('lieu', v_lieu, 'date', public.date_courte(v_date_m, v_langue)));
    select * into v_m from public.missions where id = new.mission_id;
    perform public.envoyer_mail('candidature_refusee', new.hotesse_id,
      jsonb_build_object('nom_etablissement', v_lieu, 'titre_mission', v_m.titre, 'lien', 'https://damup.fr/hotesse.html'));
  elsif new.statut = 'expiree' then
    select e.nom, m.date, coalesce(p.langue, 'fr') into v_lieu, v_date_m, v_langue
      from public.missions m
      join public.etablissements e on e.id = m.etablissement_id
      join public.profiles p on p.id = new.hotesse_id
     where m.id = new.mission_id;
    perform public.notifier_utilisateur(new.hotesse_id, 'notif.expiree',
      jsonb_build_object('lieu', v_lieu, 'date', public.date_courte(v_date_m, v_langue)));
  elsif new.statut = 'confirmee' then
    select m.date, coalesce(p.langue, 'fr') into v_date_m, v_langue
      from public.missions m join public.profiles p on p.id = m.etablissement_id
     where m.id = new.mission_id;
    perform public.notifier_utilisateur(
      (select etablissement_id from public.missions where id = new.mission_id),
      'notif.confirmee_etab', jsonb_build_object('date', public.date_courte(v_date_m, v_langue)));
    select * into v_m from public.missions where id = new.mission_id;
    perform public.envoyer_mail('presence_confirmee', v_m.etablissement_id,
      jsonb_build_object('titre_mission', v_m.titre, 'date_mission', public.date_courte(v_date_m, v_langue),
        'horaires', public.heure_courte(v_m.heure_debut, v_langue) || ' - ' || public.heure_courte(v_m.heure_fin, v_langue),
        'prenom_hotesse', coalesce((select prenom from public.hotesses where id = new.hotesse_id), ''),
        'lien', 'https://damup.fr/etablissement.html'));
  end if;
  return new;
end; $function$;
