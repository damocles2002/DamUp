-- ============================================================
--  DamUp : confirmation 48 h + rappel e-mail hôtesse (s27)
--  1) Délai de confirmation passé de 12 h à 48 h.
--  2) Rappel e-mail à l'hôtesse 1 h avant expiration (en plus
--     de la notification push existante).
-- ============================================================

-- ---------- 1) Délai de confirmation : 48 h ----------
CREATE OR REPLACE FUNCTION public.controle_candidature()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_m public.missions%rowtype;
  v_pris int;
  v_debut timestamptz;
begin
  if current_user not in ('authenticated', 'anon') or public.is_admin() then return new; end if;
  select * into v_m from public.missions where id = new.mission_id;
  v_debut := (v_m.date + v_m.heure_debut) at time zone 'Europe/Paris';

  if tg_op = 'INSERT' then
    if new.hotesse_id is distinct from auth.uid() then raise exception 'Modification non autorisée.'; end if;
    if public.est_suspendu() then raise exception 'Ton compte est suspendu. Contacte DamUp.'; end if;
    if not exists (select 1 from public.hotesses h where h.id = auth.uid() and h.verifie) then
      raise exception 'Ton profil doit être validé par DamUp avant de postuler.';
    end if;
    if not public.abonnement_ok(auth.uid()) then
      raise exception 'Ton abonnement est terminé : renouvelle-le pour postuler.';
    end if;
    if v_m.statut <> 'ouverte' or v_debut <= now() then
      raise exception 'Cette mission n''accepte plus de candidatures.';
    end if;
    new.statut := 'en_attente'; new.qr_code := null; new.annulation := false;
    new.confirme_a := null; new.presente_a := null;
    return new;
  end if;

  if new.mission_id is distinct from old.mission_id or new.hotesse_id is distinct from old.hotesse_id
     or new.groupe_id is distinct from old.groupe_id or new.qr_code is distinct from old.qr_code
     or new.confirme_a is distinct from old.confirme_a or new.presente_a is distinct from old.presente_a
     or new.retard_annonce_min is distinct from old.retard_annonce_min
     or new.retard_annonce_le is distinct from old.retard_annonce_le
     or new.retard_min is distinct from old.retard_min
     or new.absence_declaree_le is distinct from old.absence_declaree_le
     or new.sanction_annulee_le is distinct from old.sanction_annulee_le then
    raise exception 'Modification non autorisée.';
  end if;

  if auth.uid() = v_m.etablissement_id then
    if new.annulation is distinct from old.annulation then raise exception 'Modification non autorisée.'; end if;
    if new.statut is distinct from old.statut then
      if not ((old.statut = 'en_attente' and new.statut in ('acceptee', 'refusee'))
              or (old.statut = 'acceptee' and new.statut = 'refusee')) then
        raise exception 'Changement de statut non autorisé.';
      end if;
      if new.statut = 'acceptee' then
        select count(*) into v_pris from public.candidatures
         where mission_id = new.mission_id and id <> new.id
           and statut in ('acceptee', 'confirmee') and not annulation;
        if v_pris >= v_m.nb_hotesses then
          raise exception 'Toutes les places de cette mission sont déjà prises.';
        end if;
        -- délai de confirmation : 48 h (ou 6 h si la mission a déjà commencé)
        new.confirme_a := case
          when v_debut <= now() then now() + interval '6 hours'
          else least(now() + interval '48 hours', v_debut)
        end;
      end if;
    end if;

  elsif auth.uid() = old.hotesse_id then
    if new.statut is distinct from old.statut then
      if not (old.statut = 'acceptee' and new.statut = 'confirmee') then
        raise exception 'Changement de statut non autorisé.';
      end if;
      if old.annulation then raise exception 'Cette candidature a été annulée.'; end if;
      if now() > coalesce(old.confirme_a, v_debut) then
        raise exception 'Le délai de confirmation est dépassé.';
      end if;
      new.qr_code := replace(gen_random_uuid()::text, '-', '');
    end if;
    if old.annulation and not new.annulation then raise exception 'Une annulation ne peut pas être retirée.'; end if;
    if new.annulation and not old.annulation and v_debut <= now() then
      raise exception 'La mission a déjà commencé, l''annulation n''est plus possible.';
    end if;

  else
    raise exception 'Modification non autorisée.';
  end if;
  return new;
end; $function$;

-- ---------- 2) Rappel e-mail hôtesse (taches_auto) ----------
CREATE OR REPLACE FUNCTION public.taches_auto()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
begin
  -- rappel confirmation (1 h avant expiration) : notification push + e-mail
  for r in
    select c.hotesse_id, c.confirme_a, coalesce(p.langue, 'fr') as langue
    from public.candidatures c join public.profiles p on p.id = c.hotesse_id
    where c.statut = 'acceptee' and not c.annulation and not c.rappel_envoye
      and c.confirme_a > now() and c.confirme_a - now() <= interval '1 hour'
  loop
    update public.candidatures set rappel_envoye = true
     where hotesse_id = r.hotesse_id and statut = 'acceptee' and not rappel_envoye;
    insert into public.notifications (user_id, message, cle, params)
    values (r.hotesse_id,
            public.traduire('notif.rappel_confirmation', r.langue,
              jsonb_build_object('heure', public.heure_courte(r.confirme_a, r.langue))),
            'notif.rappel_confirmation',
            jsonb_build_object('heure', public.heure_courte(r.confirme_a, r.langue)));
    perform public.envoyer_mail('rappel_confirmation', r.hotesse_id,
      jsonb_build_object('heure', public.heure_courte(r.confirme_a, r.langue),
                         'lien', 'https://damup.fr/hotesse.html'));
  end loop;

  -- acceptations non confirmées à temps
  update public.candidatures set statut = 'expiree'
   where statut = 'acceptee' and not annulation
     and confirme_a is not null and confirme_a < now();

  -- e-mail pro : fin d'essai des établissements (3 jours avant)
  perform public.envoyer_mail('fin_essai', p.id,
    jsonb_build_object('date_fin_essai', public.date_courte(p.actif_jusqu_a::date, coalesce(p.langue, 'fr')),
      'lien', 'https://damup.fr/etablissement.html'))
    from public.profiles p
   where p.type = 'etablissement'
     and p.actif_jusqu_a between now() and now() + interval '3 days'
     and p.rappel_fin_envoye_pour is distinct from p.actif_jusqu_a
     and public.reglage_bool('paiement_etablissements_actif', false);

  -- rappels de fin d'abonnement (3 jours avant)
  with a_prevenir as (
    update public.profiles p set rappel_fin_envoye_pour = p.actif_jusqu_a
     where p.actif_jusqu_a between now() and now() + interval '3 days'
       and p.rappel_fin_envoye_pour is distinct from p.actif_jusqu_a
       and ((p.type = 'etablissement' and public.reglage_bool('paiement_etablissements_actif', false))
         or (p.type = 'hotesse' and public.reglage_bool('paiement_hotesses_actif', false)))
    returning p.id, p.actif_jusqu_a, p.langue, p.type
  )
  insert into public.notifications (user_id, message, cle, params)
  select a.id,
         public.traduire('notif.fin_abonnement', a.langue,
           jsonb_build_object('date', public.date_courte(a.actif_jusqu_a::date, a.langue))),
         'notif.fin_abonnement',
         jsonb_build_object('date', public.date_courte(a.actif_jusqu_a::date, a.langue))
    from a_prevenir a
  union all
  select e.user_id,
         public.traduire('notif.fin_abonnement_admin', 'fr', jsonb_build_object('n', (select count(*) from a_prevenir))),
         'notif.fin_abonnement_admin',
         jsonb_build_object('n', (select count(*) from a_prevenir))
    from public.equipe e join public.profiles p on p.id = e.user_id
   where p.type = 'admin' and not e.suspendu and not p.suspendu
     and (e.proprietaire or coalesce((e.droits->>'voir_finances')::boolean, false) or coalesce((e.droits->>'paiements')::boolean, false))
     and exists (select 1 from a_prevenir);

  -- missions terminées
  update public.missions set statut = 'terminee'
   where statut in ('ouverte', 'cloturee', 'en_cours')
     and ((date + heure_fin + case when heure_fin <= heure_debut then interval '1 day' else interval '0' end)
          at time zone 'Europe/Paris') < now();

  -- hôtesses non scannées : notifier l'établissement (une fois par candidature)
  perform public.notifier_presences_non_scannees();

  -- invitations copine expirées
  perform public.expirer_invitations_copine();
end; $function$;
