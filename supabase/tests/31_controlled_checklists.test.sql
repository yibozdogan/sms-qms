begin;
select plan(42);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c8000000-0000-0000-0000-000000000001', 'dir@den.test'), ('c8000000-0000-0000-0000-000000000002', 'sm@den.test'),
  ('c8000000-0000-0000-0000-000000000003', 'saha@den.test'), ('c8000000-0000-0000-0000-000000000004', 'denetci@den.test'), ('c8000000-0000-0000-0000-000000000005', 'yeni@den.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.checklist_templates set active = false, approved_at = null, document_code = 'ESKI-' || document_code where active or document_code is not null;
update public.profiles set active = true where id::text like 'c8000000-%';
insert into public.user_roles (user_id, role) values
  ('c8000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c8000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c8000000-0000-0000-0000-000000000003', 'post_holder'), ('c8000000-0000-0000-0000-000000000004', 'staff'), ('c8000000-0000-0000-0000-000000000005', 'staff');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"c8000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
create function pg_temp.aal1(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"c8000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal1"}', n), true) $$;
create function pg_temp.svc(p_name text) returns uuid language sql security definer as $$
  select s.id from public.provider_services s join public.service_providers p on p.id = s.provider_id where p.name = p_name order by s.created_at desc limit 1 $$;
create function pg_temp.den(p_name text) returns uuid language sql security definer as $$
  select a.id from public.audits a where a.provider_service_id = pg_temp.svc(p_name) and a.number not like '%ESKI%' order by (a.status = 'iptal'), a.number desc limit 1 $$;
create function pg_temp.planla(p_name text, p_purpose text, p_method text, p_day date, p_reason text default null) returns uuid language sql as $$
  select public.plan_provider_audit(pg_temp.svc(p_name), jsonb_build_object('purpose', p_purpose, 'method', p_method, 'planned_date', p_day,
    'lead_auditor_id', 'c8000000-0000-0000-0000-000000000004', 'unscheduled_reason', p_reason)) $$;
do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"c8000000-0000-0000-0000-000000000003","HS-EGT":"c8000000-0000-0000-0000-000000000003","HS-YER":"c8000000-0000-0000-0000-000000000003","HS-DSP":"c8000000-0000-0000-0000-000000000003"}');
insert into public.auditor_authorizations (auditor_id, area_id) select 'c8000000-0000-0000-0000-000000000004', id from public.audit_areas where kind = 'saglayici'
  on conflict (auditor_id, area_id) do update set active = true;
select public.add_provider_service('{"name":"Firma","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
create function pg_temp.rapor(p_summary text) returns jsonb language sql as $$
  select jsonb_build_object('summary', p_summary, 'representatives', 'Kalite müdürü', 'checks', jsonb_build_object('approval_valid', 'evet', 'scope_covers', 'evet', 'audit_right', 'uygun_degil',
    'authority_right', 'uygun_degil', 'closure_terms', 'uygun_degil', 'approval_notice', 'uygun_degil', 'safety_notice', 'uygun_degil')) $$;
create function pg_temp.satir(p_name text, n integer) returns uuid language sql security definer as $$ select id from public.audit_checklist_items where audit_id = pg_temp.den(p_name) and sort_order = n $$;
grant execute on function pg_temp.rapor(text), pg_temp.satir(text, integer) to authenticated;
-- Belge metni uydurmadır; gerçek listeler depoda tutulmaz.
create function pg_temp.belge(p_code text, p_rev text, p_on date, n integer default 3) returns jsonb language sql as $$
  select jsonb_build_object('code', p_code, 'revision', p_rev, 'title', 'Deneme Listesi', 'effective_on', p_on, 'items',
    (select jsonb_agg(jsonb_build_object('section', case when i < 3 then 'A. Ortak' else 'B. Hizmete özgü' end, 'basis', 'Dayanak ' || i || '; sözleşme', 'question', p_code || ' soru ' || i || ' Rev.' || p_rev) order by i) from generate_series(1, n) i)) $$;
create function pg_temp.liste(p_code text, p_rev text) returns uuid language sql security definer as $$ select id from public.checklist_templates where document_code = p_code and document_revision = p_rev $$;
grant execute on function pg_temp.belge(text, text, date, integer), pg_temp.liste(text, text) to authenticated;
insert into public.audit_areas (id, code, name, manager_id) values ('c8000000-0000-0000-0000-0000000031e1', 'DENEME-IC', 'Deneme iç saha', 'c8000000-0000-0000-0000-000000000003');
insert into public.checklist_templates (id, area_id, title, active) select 'c8000000-0000-0000-0000-0000000031a1', id, 'Eski form', false from public.audit_areas where code = 'HS-DSP';
insert into public.checklist_template_items (template_id, sort_order, question) values ('c8000000-0000-0000-0000-0000000031a1', 1, 'Eski soru');
update public.checklist_templates set active = true where id = 'c8000000-0000-0000-0000-0000000031a1';

-- Yükleme
select pg_temp.kim(4);
select throws_ok($$ select public.load_checklist_document(pg_temp.belge('CL-QM-021', '00', '2026-11-02')) $$, '42501', null, 'listeyi yalnız Direktör yükler');
select pg_temp.kim(1);
select throws_like($$ select public.load_checklist_document(pg_temp.belge('CL-QM-008', '00', '2026-11-02')) $$, 'CL-QM-008 için saha yok%', 'başka belge yüklenmez');
select throws_ok($$ select public.load_checklist_document(pg_temp.belge('CL-QM-021', '1', '2026-11-02')) $$, '23514', 'Belgenin revizyonu, adı veya maddeleri eksik', 'revizyon iki hanelidir');
select throws_ok($$ select public.load_checklist_document(pg_temp.belge('CL-QM-021', '00', '2026-11-02') || '{"items":[{"section":"A","basis":" ","question":"Soru"}]}') $$, '23514', null, 'dayanaksız madde yüklenmez');
select lives_ok($$ select public.load_checklist_document(pg_temp.belge('CL-QM-021', '00', '2026-11-02', 5)) $$, 'liste yüklenir');
select lives_ok($$ select public.load_checklist_document(pg_temp.belge('CL-QM-021', '00', '2026-11-02')) $$, 'etkinleşmemiş liste yeniden yüklenir');
select throws_like($$ select public.load_checklist_documents(jsonb_build_array(pg_temp.belge('CL-QM-018', '00', '2026-11-02'), pg_temp.belge('CL-QM-008', '00', '2026-11-02'))) $$, 'CL-QM-008 için saha yok%', 'birlikte yüklenen belgelerden biri reddedilebilir');
select is(pg_temp.liste('CL-QM-018', '00'), null, 'biri reddedilince hiçbiri yüklenmez');
select throws_ok($$ select public.load_checklist_documents(jsonb_build_array(pg_temp.belge('CL-QM-018', '00', '2026-11-02'), pg_temp.belge('CL-QM-018', '01', '2026-11-02'))) $$, '23514', 'Aynı kontrol listesinden iki dosya seçildi', 'aynı listeden iki dosya yüklenmez');
select lives_ok($$ select public.load_checklist_documents(jsonb_build_array(pg_temp.belge('CL-QM-018', '00', '2026-11-02'), pg_temp.belge('CL-QM-019', '00', '2026-11-02'))) $$, 'birden çok belge birlikte yüklenir');
select is((select count(*)::int from public.checklist_template_items where template_id = pg_temp.liste('CL-QM-021', '00')), 3, 'yeniden yükleme maddeleri yeniler');
select results_eq($$ select title, active, approved_at is null from public.checklist_templates where id = pg_temp.liste('CL-QM-021', '00') $$, $$ values ('CL-QM-021 Rev.00 Deneme Listesi', false, true) $$, 'liste pasif gelir');
select is((select title from public.checklist_templates where active and area_id = (select id from public.audit_areas where code = 'HS-DSP')), 'Eski form', 'yükleme sahanın formunu değiştirmez');

-- Elle değiştirilemez
select throws_ok($$ update public.checklist_templates set active = true where id = pg_temp.liste('CL-QM-021', '00') $$, '42501', null, 'liste tabloya yazarak etkinleştirilemez');
select throws_ok($$ insert into public.checklist_templates (area_id, title, active, document_code, document_revision) select id, 'x', false, 'CL-QM-021', '05' from public.audit_areas where code = 'HS-DSP' $$, '42501', null, 'liste tabloya yazarak eklenemez');
select throws_ok($$ update public.checklist_template_items set question = 'x' where template_id = pg_temp.liste('CL-QM-021', '00') $$, '42501', null, 'madde değiştirilemez');
select throws_ok($$ insert into public.checklist_template_items (template_id, sort_order, question) values (pg_temp.liste('CL-QM-021', '00'), 9, 'x') $$, '42501', null, 'madde eklenemez');

-- Etkinleştirme
select throws_ok($$ select public.activate_checklist_document(pg_temp.liste('CL-QM-021', '00'), public.istanbul_today() + 1, 'Onay') $$, '23514', 'Liste yürürlük tarihinden önce etkinleştirilemez', 'ileri tarihli liste etkinleşmez');
select throws_ok($$ select public.activate_checklist_document(pg_temp.liste('CL-QM-021', '00'), public.istanbul_today(), ' ') $$, '23514', 'Yürürlük onayının nerede verildiğini yazın', 'onay kaydı zorunludur');
select pg_temp.kim(4);
select throws_ok($$ select public.activate_checklist_document(pg_temp.liste('CL-QM-021', '00'), public.istanbul_today(), 'Onay') $$, '42501', null, 'listeyi yalnız Direktör etkinleştirir');
select pg_temp.kim(1);
select lives_ok($$ select public.activate_checklist_document(pg_temp.liste('CL-QM-021', '00'), public.istanbul_today(), 'Onay kaydı') $$, 'Direktör etkinleştirir');
select is((select count(*)::int from public.checklist_templates where active and area_id = (select id from public.audit_areas where code = 'HS-DSP')), 1, 'sahanın önceki formu pasifleşir');
select throws_like($$ update public.checklist_templates set active = true where id = 'c8000000-0000-0000-0000-0000000031a1' $$, 'Bu sahada CL-QM-021 kullanılır%', 'eski form geri açılamaz');
select throws_like($$ select public.load_checklist_document(pg_temp.belge('CL-QM-021', '00', '2026-11-02')) $$, 'CL-QM-021 Rev.00 yürürlüğe alınmış%', 'yürürlükteki revizyonun üzerine yazılmaz');

-- Denetim
select pg_temp.planla('Firma', 'ilk', 'uzaktan', public.istanbul_today());
select public.load_checklist_document(pg_temp.belge('CL-QM-021', '01', public.istanbul_today(), 4));
select pg_temp.aal1(4);
select throws_ok($$ select public.start_audit(pg_temp.den('Firma')) $$, '42501', null, 'iki adımlı giriş yapmamış baş denetçi denetimi başlatamaz');
select pg_temp.kim(4);
select public.start_audit(pg_temp.den('Firma'));
select pg_temp.aal1(4);
select throws_ok($$ select public.add_audit_question(pg_temp.den('Firma'), 'Ek soru?', 'Sözleşme 4') $$, '42501', null, 'iki adımlı giriş yapmamış baş denetçi soru ekleyemez');
select pg_temp.kim(4);
select results_eq($$ select sort_order, section, basis, question from public.audit_checklist_items where audit_id = pg_temp.den('Firma') order by 1 $$,
  $$ values (1, 'A. Ortak', 'Dayanak 1; sözleşme', 'CL-QM-021 soru 1 Rev.00'), (2, 'A. Ortak', 'Dayanak 2; sözleşme', 'CL-QM-021 soru 2 Rev.00'), (3, 'B. Hizmete özgü', 'Dayanak 3; sözleşme', 'CL-QM-021 soru 3 Rev.00') $$,
  'denetim yürürlükteki revizyonu, bölümü ve dayanağıyla alır');
select throws_ok($$ select public.add_audit_question(pg_temp.den('Firma'), 'Soru', '') $$, '23514', 'Ek sorunun metnini ve dayanağını yazın', 'dayanaksız ek soru eklenmez');
select lives_ok($$ select public.add_audit_question(pg_temp.den('Firma'), 'Ek soru?', 'Sözleşme 4') $$, 'denetçi ek soru ekler');
select pg_temp.kim(3);
select throws_ok($$ select public.add_audit_question(pg_temp.den('Firma'), 'Ek soru?', 'Sözleşme 4') $$, '42501', null, 'başkası ek soru ekleyemez');

-- Yeni revizyon yürüyen denetimi etkilemez
select pg_temp.kim(1);
select lives_ok($$ select public.activate_checklist_document(pg_temp.liste('CL-QM-021', '01'), public.istanbul_today(), 'Onay kaydı 2') $$, 'yeni revizyon etkinleşir');
select throws_ok($$ select public.activate_checklist_document(pg_temp.liste('CL-QM-021', '00'), public.istanbul_today(), 'x') $$, '23514', null, 'eski revizyon yeniden etkinleşmez');
select pg_temp.kim(4);
update public.audit_checklist_items set result = 'uygun' where audit_id = pg_temp.den('Firma');
update public.audit_checklist_items set result = 'uygunsuz', evidence_note = 'Kayıt yok', proposed_level = 'seviye_2' where id = pg_temp.satir('Firma', 3);
select public.report_level1_now(pg_temp.satir('Firma', 4), 'Yetkisiz personel');
select public.finish_provider_audit(pg_temp.den('Firma'), null);
select results_eq($$ select level::text, basis from public.findings where audit_id = pg_temp.den('Firma') order by level $$, $$ values ('seviye_1', 'Sözleşme 4'), ('seviye_2', 'Dayanak 3; sözleşme') $$, 'dayanak bulguya geçer');
select throws_ok($$ select public.add_audit_question(pg_temp.den('Firma'), 'Ek soru?', 'Sözleşme 4') $$, '23514', null, 'biten denetime soru eklenmez');
select throws_ok($$ update public.findings set basis = 'x' where audit_id = pg_temp.den('Firma') $$, '42501', null, 'dayanak elle değişmez');
select public.submit_provider_report(pg_temp.den('Firma'), pg_temp.rapor('Özet'));
select results_eq($$ select r->>'checklist', r->'items'->2->>'ref', r->'items'->2->>'section', r->'items'->3->>'ref' from public.provider_report(pg_temp.den('Firma'), null) r $$,
  $$ values ('CL-QM-021 Rev.00 Deneme Listesi', 'Dayanak 3; sözleşme', 'B. Hizmete özgü', 'Sözleşme 4') $$, 'raporda kullanılan revizyon, bölüm ve dayanak yazar');
select pg_temp.kim(3);
select is((select count(*)::int from public.findings where audit_id = pg_temp.den('Firma') and basis is not null), 2, 'bulgunun sahibi dayanağı görür');

-- Aynı hizmette aynı madde yeniden UD olursa tekrar eden bulgudur
select pg_temp.kim(1);
insert into public.findings (source, area_id, level, title, description, owner_id, basis) values ('uygunsuzluk_raporu', 'c8000000-0000-0000-0000-0000000031e1', 'gozlem', 'Elle', 'Elle', 'c8000000-0000-0000-0000-000000000003', 'Uydurma dayanak');
select results_eq($$ select basis from public.findings where title = 'Elle' and raised_by = 'c8000000-0000-0000-0000-000000000001' $$, $$ values (null::text) $$, 'istemci bulguya dayanak yazamaz');
reset role;
create temp table birinci as select pg_temp.den('Firma') as id;
create temp table ikinci (id uuid default 'c8000000-0000-0000-0000-0000000031d1'); insert into ikinci default values;
-- Planlama kuralları bu denemenin konusu değildir; satır tetikleyicisiz eklenir.
set local session_replication_role = replica;
insert into public.audits (id, number, title, area_id, provider_service_id, type, purpose, method, planned_date, lead_auditor_id, unscheduled_reason, status, started_at)
  select 'c8000000-0000-0000-0000-0000000031d1', 'REP-DENEME', title, area_id, provider_service_id, 'plansiz', 'plansiz', method, planned_date, lead_auditor_id, 'tekrar', 'yurutuluyor', now() from public.audits where id = (select id from birinci);
set local session_replication_role = origin;
insert into public.audit_checklist_items (audit_id, sort_order, section, basis, question) values
  ((select id from ikinci), 1, 'B', 'Dayanak 3; sözleşme', 'CL-QM-021 soru 3 Rev.00'), ((select id from ikinci), 2, 'B', 'Başka dayanak', 'CL-QM-021 soru 2 Rev.00');
select public.insert_provider_finding(pg_temp.svc('Firma'), (select id from ikinci), null, 'seviye_2', question, 'Yine yok') from public.audit_checklist_items where audit_id = (select id from ikinci) order by sort_order;
select is((select r.title from public.findings f join public.findings r on r.id = f.repeat_of_id where f.audit_id = (select id from ikinci) and f.basis = 'Dayanak 3; sözleşme' and r.audit_id = (select id from birinci)), 'CL-QM-021 soru 3 Rev.00', 'aynı maddenin bulgusu tekrar sayılır');
select is((select repeat_of_id from public.findings where audit_id = (select id from ikinci) and basis = 'Başka dayanak'), null, 'başka madde tekrar sayılmaz');

-- Bankadan form oluşturma kontrollü listenin yerine geçemez
reset role;
insert into public.checklist_questions (id, key, topic, sort_order, question) values ('c8000000-0000-0000-0000-0000000031b1', 'DENEME-01', 'DENEME', 1, 'Banka sorusu');
set local role authenticated;
select pg_temp.kim(1);
select throws_like($$ select public.create_checklist_template((select id from public.audit_areas where code = 'HS-DSP'), 'Form', array['c8000000-0000-0000-0000-0000000031b1']::uuid[], '{}') $$, 'Bu sahada CL-QM-021 kullanılır%', 'bankadan form listenin yerine geçmez');
select is((select title from public.checklist_templates where active and area_id = (select id from public.audit_areas where code = 'HS-DSP')), 'CL-QM-021 Rev.01 Deneme Listesi', 'yürürlükteki liste yerinde kalır');
select * from finish();
rollback;
