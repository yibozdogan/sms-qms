begin;
select plan(18);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c7000000-0000-0000-0000-000000000001', 'dir@den.test'), ('c7000000-0000-0000-0000-000000000002', 'sm@den.test'),
  ('c7000000-0000-0000-0000-000000000003', 'saha@den.test'), ('c7000000-0000-0000-0000-000000000004', 'denetci@den.test'), ('c7000000-0000-0000-0000-000000000005', 'yeni@den.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.checklist_templates set active = false, approved_at = null, document_code = 'ESKI-' || document_code where active or document_code is not null;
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
select public.add_provider_service('{"name":"Yazili","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Seyrek","country":"TR","city":"Van","service_type":"yer_hizmeti","scope":"Kapsam","approval_state":"otorite_onayli","station":"LTCI","tier":3}');

create function pg_temp.rapor(p_summary text) returns jsonb language sql as $$
  select jsonb_build_object('summary', p_summary, 'representatives', 'Kalite müdürü', 'checks', jsonb_build_object('approval_valid', 'evet', 'scope_covers', 'evet', 'audit_right', 'uygun_degil',
    'authority_right', 'uygun_degil', 'closure_terms', 'uygun_degil', 'approval_notice', 'uygun_degil', 'safety_notice', 'uygun_degil')) $$;
create function pg_temp.satir(p_name text, n integer) returns uuid language sql security definer as $$ select id from public.audit_checklist_items where audit_id = pg_temp.den(p_name) and sort_order = n $$;
grant execute on function pg_temp.rapor(text), pg_temp.satir(text, integer) to authenticated;
insert into public.checklist_templates (id, area_id, title) select 'c7000000-0000-0000-0000-0000000030a1', id, 'CL deneme' from public.audit_areas where code = 'HS-DSP';
insert into public.checklist_template_items (template_id, sort_order, question) select 'c7000000-0000-0000-0000-0000000030a1', n, 'Soru ' || n from generate_series(1, 4) n;
select pg_temp.planla('Firma', 'ilk', 'uzaktan', public.istanbul_today()), pg_temp.planla('Yazili', 'ilk', 'yazili', public.istanbul_today());


-- NCR bağlantısı elle kurulamaz
select pg_temp.kim(4);
select public.start_audit(pg_temp.den('Firma'));
select public.add_audit_observation(pg_temp.den('Firma'), 'Öneri', 'Açıklama');
select throws_ok($$ update public.audit_checklist_items set result = 'uygunsuz', evidence_note = 'x', proposed_level = 'seviye_2',
  finding_id = (select id from public.findings where audit_id = pg_temp.den('Firma') and level = 'gozlem') where id = pg_temp.satir('Firma', 1) $$,
  '23514', 'Sağlayıcı denetiminde bulgu bağlantısını sistem kurar', 'UD bir gözleme bağlanıp Seviye 2 olmaktan kaçamaz');
update public.audit_checklist_items set result = 'uygun' where audit_id = pg_temp.den('Firma');
update public.audit_checklist_items set result = 'uygunsuz', evidence_note = 'Kayıt yok', proposed_level = 'seviye_2' where id = pg_temp.satir('Firma', 2);
select lives_ok($$ select public.finish_provider_audit(pg_temp.den('Firma'), null) $$, 'denetim biter, sistem bağlantıyı kurar');
select public.submit_provider_report(pg_temp.den('Firma'), pg_temp.rapor('Özet'));

-- Raporu bekleyen denetimin baş denetçisi sahanın sorumlusu olamaz
select pg_temp.kim(1);
select throws_ok($$ select public.setup_provider_areas('{"HS-MRO":"c7000000-0000-0000-0000-000000000003","HS-EGT":"c7000000-0000-0000-0000-000000000003","HS-YER":"c7000000-0000-0000-0000-000000000003","HS-DSP":"c7000000-0000-0000-0000-000000000004"}') $$,
  '23514', null, 'onay bekleyen raporun denetçisi saha sorumlusu yapılamaz');
select public.decide_provider_report(pg_temp.den('Firma'), true, null);

-- Bulgu sahibi elle değişmez, sahanın direktörüyle değişir
create function pg_temp.fid() returns uuid language sql security definer as $$ select id from public.findings where audit_id = pg_temp.den('Firma') and level = 'seviye_2' $$;
select public.confirm_finding_delivery(pg_temp.fid(), public.istanbul_today());
select throws_ok($$ update public.findings set owner_id = 'c7000000-0000-0000-0000-000000000005' where id = pg_temp.fid() $$, '23514', 'Sağlayıcı bulgusunun sahibi sahanın direktörüdür', 'sahibi tabloya yazılamaz');
select throws_ok($$ update public.findings set area_id = (select id from public.audit_areas where code = 'HS-MRO') where id = pg_temp.fid() $$, '23514', 'Sağlayıcı bulgusunun sahibi sahanın direktörüdür', 'sahası tabloya yazılamaz');
select lives_ok($$ select public.setup_provider_areas('{"HS-MRO":"c7000000-0000-0000-0000-000000000003","HS-EGT":"c7000000-0000-0000-0000-000000000003","HS-YER":"c7000000-0000-0000-0000-000000000003","HS-DSP":"c7000000-0000-0000-0000-000000000005"}') $$, 'saha direktörü değişir');
reset role;
select is((select owner_id from public.findings where id = pg_temp.fid()), 'c7000000-0000-0000-0000-000000000005', 'açık bulgu yeni direktöre geçer');
select is((select owner_id from public.due_items where source_table = 'findings' and source_id = pg_temp.fid() and state = 'open'), 'c7000000-0000-0000-0000-000000000005', 'CAP işi de geçer');

-- Rapor
update public.provider_services set scope = 'Sonradan değişen kapsam' where id = pg_temp.svc('Firma');
set local role authenticated;
select pg_temp.kim(1);
select public.revise_provider_report(pg_temp.den('Firma'), pg_temp.rapor('Düzeltilmiş'), 'Yazım');
select results_eq($$ select r->>'summary', r->'provider'->>'scope', r->>'revision' from public.provider_report(pg_temp.den('Firma'), null) r $$, $$ values ('Düzeltilmiş', 'Kapsam', '1') $$, 'düzeltme, firmanın bugünkü bilgisini eski rapora taşımaz');
select is(public.provider_report(pg_temp.den('Firma'), 9), null, 'olmayan revizyon taslak gibi gösterilmez');
select public.decide_provider_status(pg_temp.svc('Firma'), jsonb_build_object('status', 'aday', 'note', 'Bekliyor', 'audit_id', pg_temp.den('Firma')), null);
select pg_temp.kim(4);
select is(public.provider_report(pg_temp.den('Firma'), null)->'decisions'->0->>'note', 'Bekliyor', 'baş denetçinin raporunda karar görünür');

-- Matris: firmanın denetimi MMA maddesini kontrol edilmiş yapmaz
reset role;
insert into public.authorities (id, code, name) values ('c7000000-0000-0000-0000-0000000030b0', 'T-MATRIS', 'Deneme');
insert into public.regulations (id, authority_id, code, title, kind, phase) values ('c7000000-0000-0000-0000-0000000030b1', 'c7000000-0000-0000-0000-0000000030b0', 'T-MATRIS', 'Deneme', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values ('c7000000-0000-0000-0000-0000000030b2', 'c7000000-0000-0000-0000-0000000030b1', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/deneme.pdf');
set local session_replication_role = replica;
insert into public.requirements (id, revision_id, ref, sort_order, body) values ('c7000000-0000-0000-0000-0000000030b3', 'c7000000-0000-0000-0000-0000000030b2', '1', 1, 'Madde');
insert into public.audit_checklist_item_refs (item_id, requirement_id, sort_order) values (pg_temp.satir('Firma', 1), 'c7000000-0000-0000-0000-0000000030b3', 1);
set local session_replication_role = origin;
select is((select count(*)::int from public.requirement_cm_status where regulation_code = 'T-MATRIS'), 0, 'sağlayıcı denetimi uyum matrisinde kontrol sayılmaz');

-- Statü kararları
insert into public.provider_approvals (service_id, name, authority, number, valid_until, document_id, created_by)
  select pg_temp.svc('Yazili'), 'Onay', 'SHGM', '1', public.istanbul_today() + 300, public.insert_provider_document(pg_temp.svc('Yazili'), 'onay', pg_temp.dosya('Yazili')), 'c7000000-0000-0000-0000-000000000001'
  from (select set_config('request.jwt.claims', '{"sub":"c7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true)) x;
create function pg_temp.karar(p_status text, p_audit uuid default null) returns void language sql as $$
  select public.decide_provider_status(pg_temp.svc('Yazili'), jsonb_build_object('status', p_status, 'note', 'x', 'audit_id', p_audit, 'impact', false, 'follow_up_on', public.istanbul_today() + 30,
    'last_event_id', (select last_event_id from public.provider_register where id = pg_temp.svc('Yazili'))), null) $$;
create function pg_temp.kapat() returns void language plpgsql security definer as $$ begin
  set local session_replication_role = replica;
  update public.findings set status = 'kapandi', closed_at = now(), closure_note = 'x' where provider_service_id = pg_temp.svc('Yazili');
  set local session_replication_role = origin; end $$;
create temp table eski as select pg_temp.gecmis('Yazili', 'onayli', public.istanbul_today() - 60, 'yerinde') as id;
grant select on eski to authenticated;
grant execute on function pg_temp.karar(text, uuid), pg_temp.kapat() to authenticated;
set local role authenticated;
select pg_temp.kim(1);
select pg_temp.bulgu('Yazili', 'seviye_1');
select throws_ok($$ select pg_temp.karar('kosullu') $$, '23514', 'Açık Seviye 1 bulgu kapanmadan hizmete açılmaz (P-QM-013 5.9(5))', 'Seviye 1 açıkken Koşullu devam yoktur');
select lives_ok($$ select pg_temp.karar('askida') $$, 'askıya alınır');
select pg_temp.kapat();
select lives_ok($$ select pg_temp.karar('kosullu') $$, 'neden kalkınca Koşullu olur');
select throws_like($$ select pg_temp.karar('onayli', (select id from eski)) $$, 'Askıdan sonra Onaylı olması için%', 'askıdan önceki denetimle Onaylı olmaz');
create temp table yeni as select pg_temp.gecmis('Yazili', 'kosullu', public.istanbul_today(), 'yerinde') as id;
select pg_temp.bulgu('Yazili', 'seviye_2');
select throws_like($$ select pg_temp.karar('onayli', (select id from yeni)) $$, 'Açık Seviye 2 bulgu varken Onaylı olmaz%', 'açık Seviye 2 varken Onaylı olmaz');
select pg_temp.kapat();
select lives_ok($$ select pg_temp.karar('onayli', (select id from yeni)) $$, 'askıdan sonraki denetimle Onaylı olur');
select * from finish();
rollback;
