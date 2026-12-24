-- Statü kararları (tasarım Bölüm 5, K5, K8, K10) ve onaylı liste.
-- Karar Direktör'ündür. Konu sorumlu müdüre yalnız operasyona etki varsa gider; Direktör'ün kararı onu beklemez.

alter table public.notifications drop constraint notifications_reason_check;
alter table public.notifications add constraint notifications_reason_check
  check (reason in ('due_in_7', 'due_today', 'overdue', 'escalation', 'level_raised', 'extension_pending',
                    'approval_90', 'approval_60', 'approval_30', 'approval_expired', 'provider_decision'));

create or replace function public.due_items_finding_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon') and (new.state, new.due_date, new.owner_id) is distinct from (old.state, old.due_date, old.owner_id) then
    if old.source_table in ('findings', 'audits', 'finding_effectiveness_checks') then
      raise exception 'Bulgu ve denetim işleri kendi ekranlarından yönetilir' using errcode = '42501';
    elsif old.source_table in ('provider_approvals', 'provider_status_events') then
      raise exception 'Sağlayıcı işleri firma sayfasından yönetilir' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

create or replace function public.first_active_with_role(p_role public.app_role)
returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  select ur.user_id from public.user_roles ur join public.profiles p on p.id = ur.user_id
   where p.active and ur.role = p_role order by p.created_at, p.id limit 1;
$$;
revoke execute on function public.first_active_with_role(public.app_role) from public, anon, authenticated, service_role;

-- "Yeni hizmet alınmaz" nedenleri. Neden kalkınca kendiliğinden düşer. SECURITY INVOKER: kişi yalnız görebildiği kaydın nedenini alır.
create or replace function public.provider_service_blocks(p_service uuid)
returns text[] language sql stable security invoker set search_path = public, pg_temp as $$
  with s as (select * from public.provider_services where id = p_service),
  current_ as (
    select a.id, a.valid_until, c.valid, c.checked_on
      from public.provider_approvals a
      left join lateral (
        select k.valid, k.checked_on from public.provider_approval_checks k join public.provider_documents d on d.id = k.document_id
         where k.approval_id = a.id and d.state <> 'hatali' order by k.seq desc limit 1) c on true
     where a.service_id = p_service and a.required
       and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id)
  )
  select coalesce(array_agg(b order by b), '{}') from (
    select 'sozlesme_onayi' as b from s where s.contract_needs_authority and s.contract_authority_approved_on is null
    union all
    select 'onay_yok' from s where s.approval_state = 'otorite_onayli' and not exists (select 1 from current_)
    union all
    select 'onay_gecersiz:' || id from current_ where valid = false
    union all
    select 'onay_suresi:' || id from current_
     where valid is distinct from false and valid_until < public.istanbul_today() and (checked_on is null or checked_on <= valid_until)
  ) x;
$$;

create or replace function public.provider_service_listed(p_service uuid)
returns boolean language sql stable security invoker set search_path = public, pg_temp as $$
  select coalesce((select s.status in ('onayli', 'kosullu')
      and not exists (select 1 from unnest(public.provider_service_blocks(s.id)) b where b <> all (s.waived_blocks))
    from public.provider_services s where s.id = p_service), false);
$$;

-- Karar kaydını yazar, statüyü değiştirir, sahanın direktörünü bilgilendirir.
create or replace function public.apply_provider_status(p_event public.provider_status_events, p_temporary boolean, p_waived text[])
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  eid uuid;
  title_ text;
  mgr uuid;
  item uuid;
begin
  insert into public.provider_status_events (service_id, old_status, new_status, decided_as, note, article, follow_up_on, evaluation_method, evaluated_on, report_no, document_id,
                                             operation_impact, impact_note, operation_decision, decided_by)
  values (p_event.service_id, p_event.old_status, p_event.new_status, p_event.decided_as, p_event.note, p_event.article, p_event.follow_up_on, p_event.evaluation_method, p_event.evaluated_on,
          p_event.report_no, p_event.document_id, p_event.operation_impact, p_event.impact_note, p_event.operation_decision, auth.uid())
  returning id into eid;
  update public.provider_services
     set status = p_event.new_status, last_event_id = eid, temporary_measure = p_temporary, waived_blocks = p_waived,
         status_on = case when p_event.new_status is distinct from p_event.old_status then public.istanbul_today() else status_on end
   where id = p_event.service_id;
  -- Önceki karardan bekleyen operasyon işi yeni kararla kapanır.
  update public.due_items d set state = 'done' from public.provider_status_events e
   where d.source_table = 'provider_status_events' and d.source_id = e.id and e.service_id = p_event.service_id and d.state = 'open';

  select p.name || ' (' || s.scope || ')', a.manager_id into title_, mgr
    from public.provider_services s join public.service_providers p on p.id = s.provider_id join public.audit_areas a on a.id = s.area_id
   where s.id = p_event.service_id;
  if mgr <> auth.uid() then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('action', 'Sağlayıcı kararını okuyun: ' || title_, 'provider_services', p_event.service_id, mgr, public.istanbul_today() + 7) returning id into item;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date) values (item, mgr, 'provider_decision', public.istanbul_today());
  end if;
  if p_event.decided_as = 'direktor' and p_event.operation_impact then
    -- Etkin sorumlu müdür yoksa iş Direktör'de kalır; askı kararı bu yüzden engellenmez.
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('provider_decision', 'Operasyon kararı: ' || title_, 'provider_status_events', eid,
            coalesce(public.first_active_with_role('accountable_manager'), auth.uid()), public.istanbul_today()) returning id into item;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date)
    select item, d.owner_id, 'provider_decision', public.istanbul_today() from public.due_items d where d.id = item;
  end if;
  if p_event.follow_up_on is not null then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('provider_decision', 'Koşullu devam kararını gözden geçirin: ' || title_, 'provider_status_events', eid, auth.uid(), p_event.follow_up_on);
  end if;
  return eid;
end $$;
revoke execute on function public.apply_provider_status(public.provider_status_events, boolean, text[]) from public, anon, authenticated, service_role;

-- p: status ('aday' = olumsuz ilk değerlendirme), note, follow_up_on, method, evaluated_on, report_no, impact, impact_note, last_event_id
create or replace function public.decide_provider_status(p_service uuid, p jsonb, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services := public.provider_service_for_edit(p_service, true);
  e public.provider_status_events;
  target public.provider_status := nullif(p->>'status', 'aday')::public.provider_status;
begin
  if s.last_event_id is distinct from nullif(p->>'last_event_id', '')::uuid then
    raise exception 'Bu kayıt için arada başka bir karar verildi; sayfayı yenileyin' using errcode = '23514';
  end if;
  if nullif(btrim(p->>'note'), '') is null then
    raise exception 'Karar gerekçesi zorunludur' using errcode = '23514';
  end if;
  e.service_id := s.id; e.old_status := s.status; e.new_status := target; e.decided_as := 'direktor'; e.note := btrim(p->>'note');
  e.evaluation_method := nullif(p->>'method', '')::public.provider_evaluation_method;
  e.evaluated_on := nullif(p->>'evaluated_on', '')::date;
  e.report_no := nullif(btrim(p->>'report_no'), '');
  e.follow_up_on := nullif(p->>'follow_up_on', '')::date;
  e.article := 'P-QM-013 ' || case target when 'onayli' then '5.3(4)' when 'cikarildi' then '5.10(3)' when 'kullanilmaz' then '5.4'
    when 'askida' then '5.10' when 'kosullu' then case when s.status is null then '5.3(4)' else '5.10' end else '5.3' end;
  e.operation_impact := (p->>'impact')::boolean;
  e.impact_note := nullif(btrim(p->>'impact_note'), '');
  if (e.evaluation_method is null) <> (e.evaluated_on is null) or e.evaluated_on > public.istanbul_today() then
    raise exception 'Değerlendirmenin yöntemini ve tarihini birlikte girin; tarih ileri bir gün olamaz' using errcode = '23514';
  end if;

  if s.tier = 3 and target in ('onayli', 'kosullu', 'askida') then
    raise exception 'Kademe 3 sağlayıcı listeye yalnız "Kullanılmaz" statüsüyle girer (P-QM-013 5.4)' using errcode = '23514';
  end if;
  if not coalesce(case
      when s.status is null then target is null or target in ('kosullu', 'onayli') or (target = 'kullanilmaz' and s.tier = 3)
      when target is null then false
      when s.status = 'onayli' then target in ('kosullu', 'askida', 'cikarildi')
      when s.status = 'kosullu' then target in ('onayli', 'kosullu', 'askida', 'cikarildi')
      when s.status = 'askida' then target in ('askida', 'kosullu', 'cikarildi')
      when s.status = 'kullanilmaz' then target = 'cikarildi'
    end, false) then
    raise exception 'Bu statüden seçilen statüye geçilemez' using errcode = '23514';
  end if;

  -- İlk değerlendirme ve Onaylı kararı belgeli değerlendirmeye dayanır (5.3(4), K2).
  if s.status is null and target is distinct from 'kullanilmaz' or target = 'onayli' then
    if e.evaluation_method is null or p_doc is null then
      raise exception 'Değerlendirmenin yöntemi, tarihi ve belgesi zorunludur' using errcode = '23514';
    end if;
  end if;
  if s.status is null and target = 'kosullu' and s.approval_state = 'onaysiz' then
    raise exception 'Onaysız sağlayıcı, hizmet başlamadan yerinde veya canlı görüntülü denetimle doğrudan Onaylı olur (P-QM-013 5.3(3)-(4))' using errcode = '23514';
  end if;
  if s.status is null and target = 'onayli' and s.approval_state = 'otorite_onayli' then
    raise exception 'Otorite onaylı sağlayıcı önce Koşullu kaydedilir (P-QM-013 5.3(4))' using errcode = '23514';
  end if;
  if target = 'onayli' and e.evaluation_method not in ('yerinde', 'uzaktan') then
    raise exception 'Onaylı statü için yerinde veya canlı görüntülü denetim gerekir (P-QM-013 5.3(4))' using errcode = '23514';
  end if;
  if e.evaluation_method = 'rapor' and not exists (select 1 from public.provider_reports r where r.service_id = s.id and r.authority_objected_on is null) then
    raise exception 'Esas alınacak geçerli bir rapor kaydı yok (P-QM-013 5.7)' using errcode = '23514';
  end if;
  -- Hizmete açan kararlarda onayın geçerli olması gerekir. Sözleşmenin SHGM onayı ayrıca beklenebilir.
  if (target = 'onayli' or (target = 'kosullu' and s.status is distinct from 'onayli'))
     and exists (select 1 from unnest(public.provider_service_blocks(s.id)) b where b <> 'sozlesme_onayi') then
    raise exception 'Geçerli onay belgesi yok veya onayın geçerliliği teyit edilmedi' using errcode = '23514';
  end if;
  if target = 'kosullu' and s.status in ('onayli', 'kosullu') then
    if e.follow_up_on is null or e.follow_up_on <= public.istanbul_today() then
      raise exception 'Koşullu devam için ileri bir takip tarihi girin' using errcode = '23514';
    end if;
  else
    e.follow_up_on := null;
  end if;
  if target in ('askida', 'cikarildi', 'kullanilmaz') then
    if e.operation_impact is null or (e.operation_impact and e.impact_note is null) then
      raise exception 'Kararın operasyona etkisi olup olmadığını belirtin; varsa açıklayın' using errcode = '23514';
    end if;
  else
    e.operation_impact := null; e.impact_note := null;
  end if;
  if p_doc is not null then e.document_id := public.insert_provider_document(s.id, 'degerlendirme', p_doc); end if;
  perform public.apply_provider_status(e, false, '{}');
end $$;

-- Operasyona etkisi olan kararda sorumlu müdür operasyonun nasıl süreceğine karar verir (5.10(2)-(3)).
create or replace function public.decide_provider_operation(p_service uuid, p_decision text, p_note text, p_last_event uuid, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services;
  e public.provider_status_events;
  lifts boolean := p_decision in ('gecici_onlem', 'aski_kalkar');
begin
  if not public.has_role('accountable_manager') then
    raise exception 'Operasyon kararını yalnız Sorumlu Müdür verir' using errcode = '42501';
  end if;
  select * into s from public.provider_services where id = p_service for update;
  if s.id is null or s.last_event_id is distinct from p_last_event then
    raise exception 'Bu kayıt için arada başka bir karar verildi; sayfayı yenileyin' using errcode = '23514';
  end if;
  if (select x.operation_impact from public.provider_status_events x where x.service_id = s.id and x.decided_as = 'direktor' order by x.seq desc limit 1) is not true then
    raise exception 'Operasyona etkisi olduğu bildirilen bir karar yok' using errcode = '23514';
  end if;
  if p_decision not in ('karar_surer', 'gecici_onlem', 'aski_kalkar') or nullif(btrim(p_note), '') is null then
    raise exception 'Kararı seçin ve gerekçesini yazın' using errcode = '23514';
  end if;
  if lifts and s.status is distinct from 'askida' then
    raise exception 'Yalnız askıdaki hizmet için geçici önlem konabilir veya askı kaldırılabilir' using errcode = '23514';
  end if;
  if lifts and p_doc is null then
    raise exception 'Risk değerlendirmesi belgesi zorunludur (P-QM-013 5.10(2))' using errcode = '23514';
  end if;
  e.service_id := s.id; e.old_status := s.status; e.new_status := case when lifts then 'kosullu' else s.status end;
  e.decided_as := 'sorumlu_mudur'; e.article := 'P-QM-013 5.10(2)'; e.note := btrim(p_note); e.operation_decision := p_decision;
  if p_doc is not null then e.document_id := public.insert_provider_document(s.id, 'risk', p_doc); end if;
  -- Karar yalnız o anda bilinen nedenleri kaldırır; sözleşmenin SHGM onayı mevzuat şartıdır, kaldırılamaz.
  perform public.apply_provider_status(e, lifts,
    case when lifts then array_remove(public.provider_service_blocks(s.id), 'sozlesme_onayi') else '{}'::text[] end);
end $$;

do $$
declare
  fn text;
begin
  foreach fn in array array['provider_service_blocks(uuid)', 'provider_service_listed(uuid)', 'decide_provider_status(uuid, jsonb, jsonb)',
                            'decide_provider_operation(uuid, text, text, uuid, jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
end $$;

----------------------------------------------------------------------------
-- Okuma: bütün etkin personele sade onaylı liste; yetkililere F-QM-010 kaydı
----------------------------------------------------------------------------

create or replace function public.approved_provider_list()
returns table (service_id uuid, provider_id uuid, name text, country text, city text, station text, service_type public.provider_service_type,
               scope text, approvals jsonb, temporary_measure boolean)
language sql stable security definer set search_path = public, pg_temp as $$
  select s.id, p.id, p.name, p.country, p.city, s.station, s.service_type, s.scope,
         coalesce((select jsonb_agg(jsonb_build_object('name', a.name, 'authority', a.authority, 'valid_until', a.valid_until) order by a.authority, a.name)
            from public.provider_approvals a where a.service_id = s.id and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id)), '[]'),
         s.temporary_measure
    from public.provider_services s join public.service_providers p on p.id = s.provider_id
   where public.is_aal2() and public.is_active_user() and public.provider_service_listed(s.id)
   order by p.name, s.service_type, s.station;
$$;
revoke execute on function public.approved_provider_list() from public, anon, service_role;
grant execute on function public.approved_provider_list() to authenticated;

create view public.provider_register with (security_invoker = true) as
select s.id, s.provider_id, p.name, p.country, p.city, s.station, s.service_type, s.scope, a.code as area_code, a.manager_id, m.full_name as manager_name,
  s.approval_state, s.tier, s.status, s.status_on, s.last_event_id, s.temporary_measure, s.waived_blocks,
  s.contract_no, s.contract_date, s.internal_approval_no, s.contract_ends_on, s.contract_needs_authority, s.contract_authority_approved_on,
  s.service_started_on, s.note,
  public.provider_service_blocks(s.id) as blocks,
  public.provider_service_listed(s.id) as listed,
  ev.note as status_note, ev.article as status_article, ev.follow_up_on, ev.decided_as,
  -- Sorumlu müdürün kararını bekleyen, operasyona etkisi olan Direktör kararı.
  coalesce(ev.decided_as = 'direktor' and ev.operation_impact, false) as awaits_operation_decision,
  le.evaluated_on as last_evaluated_on, le.evaluation_method as last_evaluation_method, le.report_no as last_report_no,
  -- Son yerinde/canlı denetimden 12 ay; hiç yapılmadıysa hizmet başlangıcından 12 ay (5.3(4), 5.6(2)).
  case when s.status in ('onayli', 'kosullu', 'askida')
       then (coalesce(os.evaluated_on, s.service_started_on) + interval '12 months')::date end as next_evaluation_on,
  coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'authority', x.authority, 'number', x.number, 'scope', x.scope,
                                                'valid_until', x.valid_until, 'required', x.required) order by x.authority, x.name)
     from public.provider_approvals x where x.service_id = s.id and not exists (select 1 from public.provider_approvals n where n.replaces_id = x.id)), '[]') as approvals,
  (select r.title || ', ' || r.organisation || ', ' || to_char(r.report_date, 'DD.MM.YYYY') from public.provider_reports r
    where r.service_id = s.id and r.authority_objected_on is null order by r.report_date desc limit 1) as report_relied_on
from public.provider_services s
join public.service_providers p on p.id = s.provider_id
join public.audit_areas a on a.id = s.area_id
join public.profiles m on m.id = a.manager_id
left join public.provider_status_events ev on ev.id = s.last_event_id
left join lateral (select e.evaluated_on, e.evaluation_method, e.report_no from public.provider_status_events e
   where e.service_id = s.id and e.evaluated_on is not null order by e.seq desc limit 1) le on true
left join lateral (select e.evaluated_on from public.provider_status_events e
   where e.service_id = s.id and e.evaluation_method in ('yerinde', 'uzaktan') and e.new_status is not null order by e.seq desc limit 1) os on true;
revoke all on public.provider_register from anon;
revoke insert, update, delete, truncate on public.provider_register from authenticated;
grant select on public.provider_register to authenticated;
