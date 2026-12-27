begin;
select plan(33);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c7000000-0000-0000-0000-000000000001', 'dir@den.test'), ('c7000000-0000-0000-0000-000000000002', 'sm@den.test'),
  ('c7000000-0000-0000-0000-000000000003', 'saha@den.test'), ('c7000000-0000-0000-0000-000000000004', 'denetci@den.test'), ('c7000000-0000-0000-0000-000000000005', 'personel@den.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.profiles set active = true where id::text like 'c7000000-%';
insert into public.user_roles (user_id, role) values
  ('c7000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c7000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c7000000-0000-0000-0000-000000000003', 'post_holder'), ('c7000000-0000-0000-0000-000000000004', 'staff'), ('c7000000-0000-0000-0000-000000000005', 'staff');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"c7000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
create function pg_temp.svc(p_name text) returns uuid language sql security definer as $$
  select s.id from public.provider_services s join public.service_providers p on p.id = s.provider_id where p.name = p_name order by s.created_at desc limit 1 $$;
create function pg_temp.den(p_name text) returns uuid language sql security definer as $$
  select a.id from public.audits a where a.provider_service_id = pg_temp.svc(p_name) and a.number not like '%ESKI%' order by (a.status = 'iptal'), a.number desc limit 1 $$;
create function pg_temp.dosya(p_name text) returns jsonb language plpgsql security definer as $$
declare path text := (select s.provider_id from public.provider_services s where s.id = pg_temp.svc(p_name)) || '/' || gen_random_uuid() || '.pdf';
begin
  insert into storage.objects (bucket_id, name, metadata) values ('provider-documents', path, '{"size": 10, "mimetype": "application/pdf"}');
  return jsonb_build_object('path', path, 'name', 'belge.pdf');
end $$;
create function pg_temp.planla(p_name text, p_purpose text, p_method text, p_day date, p_reason text default null) returns uuid language sql as $$
  select public.plan_provider_audit(pg_temp.svc(p_name), jsonb_build_object('purpose', p_purpose, 'method', p_method, 'planned_date', p_day,
    'lead_auditor_id', 'c7000000-0000-0000-0000-000000000004', 'unscheduled_reason', p_reason)) $$;
-- Geçmişte raporlanmış denetim ve statü: kurallar atlanarak doğrudan yazılır.
create function pg_temp.gecmis(p_name text, p_status text, p_day date, p_method text, p_purpose text default 'periyodik') returns uuid language plpgsql security definer as $$
declare aid uuid := gen_random_uuid();
begin
  set local session_replication_role = replica;
  insert into public.audits (id, number, area_id, type, title, planned_date, original_planned_date, lead_auditor_id, status, started_at, reported_at, report_summary, provider_service_id, purpose, method, performed_on)
  select aid, 'REP-QM-ESKI-' || left(aid::text, 8), s.area_id, 'planli', p_name, p_day, p_day, 'c7000000-0000-0000-0000-000000000004', 'raporlandi', p_day, p_day, 'x', s.id, p_purpose::public.audit_purpose, p_method::public.provider_evaluation_method, p_day
    from public.provider_services s where s.id = pg_temp.svc(p_name);
  update public.provider_services set status = p_status::public.provider_status, status_on = p_day where id = pg_temp.svc(p_name);
  set local session_replication_role = origin;
  return aid;
end $$;
create function pg_temp.bulgu(p_name text, p_level text) returns uuid language sql as $$
  select public.add_provider_finding(pg_temp.svc(p_name), jsonb_build_object('level', p_level, 'title', p_name || ' bulgusu', 'description', 'Açıklama')) $$;
do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;
-- Ekran kararı decide_provider_suggestion ile verir; bu dosya altındaki kuralı doğrudan dener.
grant execute on function public.decide_provider_status(uuid, jsonb, jsonb) to authenticated;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"c7000000-0000-0000-0000-000000000003","HS-EGT":"c7000000-0000-0000-0000-000000000003","HS-YER":"c7000000-0000-0000-0000-000000000003","HS-DSP":"c7000000-0000-0000-0000-000000000003"}');
insert into public.auditor_authorizations (auditor_id, area_id) select 'c7000000-0000-0000-0000-000000000004', id from public.audit_areas where kind = 'saglayici'
  on conflict (auditor_id, area_id) do update set active = true;
select public.add_provider_service('{"name":"Firma","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Baska","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');

select pg_temp.gecmis('Firma', 'onayli', public.istanbul_today() - 30, 'yerinde');
select pg_temp.gecmis('Baska', 'onayli', public.istanbul_today() - 30, 'yerinde');
-- Kabul örneği: teslim 01.03.2027
reset role;
select results_eq($$ select public.finding_max_due('seviye_1', '2027-03-01'), public.finding_max_due('seviye_2', '2027-03-01'), public.finding_extension_limit('2027-05-30', '2027-03-01 12:00+03') $$,
  $$ values ('2027-03-11'::date, '2027-05-30'::date, '2027-07-14'::date) $$, 'süreler teslimin ertesi günü başlar');
set local role authenticated;

select lives_ok($$ select pg_temp.bulgu('Firma', 'seviye_2') $$, 'Direktör bulgu açar');
select results_eq($$ select source::text, due_date, awaiting_delivery, due_status, provider_name, area_code from public.findings_status where provider_name = 'Firma' $$,
  $$ values ('hizmet_saglayici', null::date, true, 'no_due', 'Firma', 'HS-DSP') $$, 'teslimden önce süre yoktur');
select results_eq($$ select owner_id from public.findings where provider_service_id = pg_temp.svc('Firma') $$, $$ values ('c7000000-0000-0000-0000-000000000003'::uuid) $$, 'sahibi sahanın direktörüdür');
select results_eq($$ select due_date from public.due_items where source_table = 'provider_findings' and state = 'open' $$, $$ values (public.business_day_after(public.istanbul_today(), 3)) $$, 'teslim teyidi 3 iş günü içinde istenir');
select throws_ok($$ update public.due_items set state = 'done' where source_table = 'provider_findings' $$, '42501', null, 'teyit işi elle kapatılmaz');
select throws_ok($$ insert into public.findings (source, area_id, level, title, description, owner_id) select 'uygunsuzluk_raporu', id, 'seviye_2', 'x', 'x', manager_id from public.audit_areas where code = 'HS-DSP' $$, '23514', null, 'sağlayıcı sahasına bağsız bulgu yazılmaz');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date)
  select id, 'a', 'b', 'c', 'd', public.istanbul_today() + 5 from public.findings where provider_service_id = pg_temp.svc('Firma');
select throws_ok($$ select public.submit_cap(id) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, '23514', null, 'teslimden önce CAP sunulmaz');
select throws_ok($$ select public.confirm_finding_delivery(id, public.istanbul_today() - 1) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, '23514', null, 'teslim bulgudan önce olamaz');
select pg_temp.kim(3);
select throws_ok($$ select public.confirm_finding_delivery(id, public.istanbul_today()) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, '42501', null, 'teslimi saha direktörü teyit edemez');
select pg_temp.kim(1);
select lives_ok($$ select public.confirm_finding_delivery(id, public.istanbul_today()) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, 'Direktör teslimi teyit eder');
select results_eq($$ select due_date, original_due_date, awaiting_delivery from public.findings_status where provider_name = 'Firma' $$, $$ values (public.istanbul_today() + 90, public.istanbul_today() + 90, false) $$, 'süre başlar');
select throws_ok($$ select public.confirm_finding_delivery(id, public.istanbul_today()) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, '23514', null, 'teslim bir kez teyit edilir');
reset role;
select is((select count(*)::int from public.due_items where kind = 'cap' and owner_id = 'c7000000-0000-0000-0000-000000000003' and due_date = public.istanbul_today() + 90), 1, 'CAP işi saha direktörüne açılır');
set local role authenticated;
select pg_temp.kim(3);
select lives_ok($$ select public.submit_cap(id) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, 'saha direktörü CAP sunar');
select lives_ok($$ select public.add_provider_finding_document(id, pg_temp.dosya('Firma')) from public.findings where provider_service_id = pg_temp.svc('Firma') $$, 'firmanın belgesini ekler');
select pg_temp.kim(1);

-- Seviye 1
select is(public.provider_service_blocks(pg_temp.svc('Baska')) @> array['onay_yok'], true, 'başlangıçta yalnız onay eksiği vardır');
select pg_temp.bulgu('Baska', 'seviye_1');
select is((select count(*)::int from unnest(public.provider_service_blocks(pg_temp.svc('Baska'))) b where b like 'seviye_1:%'), 1, 'Seviye 1 teslim beklemeden hizmeti durdurur');
reset role;
select is((select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id = 'c7000000-0000-0000-0000-000000000001' and n.reason = 'provider_decision' and d.source_id = pg_temp.svc('Baska')), 1, 'Direktör aynı gün bilgilendirilir');
select is((select count(*)::int from public.notifications where recipient_id = 'c7000000-0000-0000-0000-000000000002'), 0, 'sorumlu müdüre bildirim gitmez');
set local role authenticated;
select lives_ok($$ select public.decide_provider_status(pg_temp.svc('Baska'), '{"status":"askida","impact":false,"note":"Seviye 1"}', null) $$, 'Direktör askıya alır');
select is((select count(*)::int from public.due_items where source_table = 'provider_suggestions' and source_id = pg_temp.svc('Baska') and state = 'open'), 0, 'karar bekleyen işi kapatır');
select throws_ok($$ select public.decide_provider_status(pg_temp.svc('Baska'), jsonb_build_object('status', 'kosullu', 'note', 'x', 'last_event_id', (select last_event_id from public.provider_services where id = pg_temp.svc('Baska'))), null) $$,
  '23514', 'Açık Seviye 1 bulgu kapanmadan hizmete açılmaz (P-QM-013 5.9(5))', 'Seviye 1 açıkken hizmete açılmaz');

-- Süre aşımı: yükselmez, sorumlu müdüre gitmez, Direktör'e iş olur
reset role;
set local session_replication_role = replica;
update public.findings set due_date = public.istanbul_today() - 1, original_due_date = public.istanbul_today() - 1 where provider_service_id = pg_temp.svc('Firma');
update public.due_items set due_date = public.istanbul_today() - 1 where kind = 'cap';
set local session_replication_role = origin;
select is((select count(*)::int from public.findings_to_escalate where owner_id = 'c7000000-0000-0000-0000-000000000003'), 0, 'yükseltme listesine girmez');
select public.run_provider_rules(); select public.run_provider_rules(); select public.scan_due_items(); select public.run_finding_rules(); select public.escalate_overdue_findings();
-- Yalnız bu testin işleri sayılır; veritabanındaki başka gecikmiş işler sorumlu müdüre gidebilir.
select is((select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id = 'c7000000-0000-0000-0000-000000000002' and d.owner_id::text like 'c7000000-%'), 0, 'gecikme sorumlu müdüre bildirilmez');
select is((select count(*)::int from public.due_items where source_table = 'provider_suggestions' and source_id = pg_temp.svc('Firma') and title like 'Askıya alınsın mı?%' and state = 'open' and owner_id = 'c7000000-0000-0000-0000-000000000001'), 1, 'Direktör''e tek karar işi açılır');

-- Kapanış ve etkinlik
set local role authenticated;
select pg_temp.kim(1);
select public.review_cap(id, true, null), public.mark_cap_implemented(id, 'Yapıldı'), public.verify_finding(id, true, 'Kanıt görüldü') from public.findings where provider_service_id = pg_temp.svc('Firma');
select is((select effectiveness_due_on from public.findings_status where provider_name = 'Firma'), (public.istanbul_today() + interval '12 months')::date, 'etkinlik en geç 12 ayda');
select pg_temp.planla('Baska', 'periyodik', 'yerinde', public.istanbul_today() + 20);
select is((select effectiveness_due_on from public.findings_status where provider_name = 'Firma'), (public.istanbul_today() + interval '12 months')::date, 'başka firmanın denetimi tarihi değiştirmez');
select pg_temp.planla('Firma', 'periyodik', 'yerinde', public.istanbul_today() + 40);
select is((select effectiveness_due_on from public.findings_status where provider_name = 'Firma'), public.istanbul_today() + 40, 'aynı hizmetin sonraki denetimine bağlanır');
select lives_ok($$ select public.record_effectiveness(id, false, 'Yinelendi', 'seviye_2') from public.findings where provider_service_id = pg_temp.svc('Firma') $$, 'etkisiz bulunur');
select results_eq($$ select source::text, awaiting_delivery, repeat_of_number is not null from public.findings_status where provider_name = 'Firma' and status = 'acik' $$, $$ values ('hizmet_saglayici', true, true) $$, 'yeni NCR da sağlayıcı bulgusudur');

-- İç NCR bağlantısı
select lives_ok($$ with a as (insert into public.audit_areas (code, name, manager_id) values ('T-IC', 'İç saha', 'c7000000-0000-0000-0000-000000000003') returning id)
  select 1 from a $$, 'hazırlık: iç saha');
select lives_ok($$ insert into public.findings (source, area_id, level, title, description, owner_id, related_finding_id)
  select 'uygunsuzluk_raporu', a.id, 'seviye_2', 'Gözetim eksik', 'x', a.manager_id, (select id from public.findings where provider_service_id = pg_temp.svc('Baska')) from public.audit_areas a where a.code = 'T-IC' $$, 'iç NCR sağlayıcı bulgusuna bağlanır');
select * from finish();
rollback;
