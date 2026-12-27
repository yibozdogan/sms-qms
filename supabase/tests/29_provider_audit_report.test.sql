begin;
select plan(38);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c7000000-0000-0000-0000-000000000001', 'dir@den.test'), ('c7000000-0000-0000-0000-000000000002', 'sm@den.test'),
  ('c7000000-0000-0000-0000-000000000003', 'saha@den.test'), ('c7000000-0000-0000-0000-000000000004', 'denetci@den.test'), ('c7000000-0000-0000-0000-000000000005', 'personel@den.test');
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
insert into public.checklist_templates (id, area_id, title) select 'c7000000-0000-0000-0000-0000000000a1', id, 'CL deneme' from public.audit_areas where code = 'HS-DSP';
insert into public.checklist_template_items (template_id, sort_order, question) select 'c7000000-0000-0000-0000-0000000000a1', n, 'Soru ' || n from generate_series(1, 4) n;
select pg_temp.planla('Firma', 'ilk', 'uzaktan', public.istanbul_today()), pg_temp.planla('Yazili', 'ilk', 'yazili', public.istanbul_today());

select pg_temp.kim(4);
select results_eq($$ select name from public.audit_provider(pg_temp.den('Firma')) $$, $$ values ('Firma') $$, 'baş denetçi firmanın adını görür');
select is((select count(*)::int from public.provider_register), 0, 'baş denetçi F-QM-010 kaydını göremez');
select lives_ok($$ select public.start_audit(pg_temp.den('Firma')) $$, 'planlanan gün başlar');
select throws_ok($$ select public.report_audit(pg_temp.den('Firma'), 'x') $$, '23514', null, 'iç denetim raporlaması sağlayıcıda çalışmaz');
select throws_ok($$ update public.audit_checklist_items set result = 'gozlem' where id = pg_temp.satir('Firma', 1) $$, '23514', null, 'gözlem yanıt seçeneği değildir');
update public.audit_checklist_items set result = 'uygun' where id = pg_temp.satir('Firma', 1);
update public.audit_checklist_items set result = 'uygunsuz', evidence_note = 'Kayıt yok', proposed_level = 'seviye_2' where id = pg_temp.satir('Firma', 2);
update public.audit_checklist_items set result = 'sorulmadi' where id = pg_temp.satir('Firma', 3);
select throws_like($$ select public.finish_provider_audit(pg_temp.den('Firma'), null) $$, 'Eksik maddeler: 3, 4.%', 'eksik maddelerin numarası yazılır');
select is((select count(*)::int from public.findings where audit_id = pg_temp.den('Firma')), 0, 'bitmeden Seviye 2 bulgu açılmaz');
select lives_ok($$ select public.report_level1_now(pg_temp.satir('Firma', 4), 'Yangın riski') $$, 'Seviye 1 hemen bildirilir');
select results_eq($$ select result::text, finding_id is not null from public.audit_checklist_items where id = pg_temp.satir('Firma', 4) $$, $$ values ('uygunsuz', true) $$, 'satır UD olur ve NCR''a bağlanır');
select throws_ok($$ update public.audit_checklist_items set result = 'uygun' where id = pg_temp.satir('Firma', 4) $$, '23514', 'Bulgusu açılmış satır değiştirilemez', 'bildirilen satır geri alınmaz');
select lives_ok($$ select public.add_audit_observation(pg_temp.den('Firma'), 'Öneri', 'Form sadeleşebilir') $$, 'gözlem ayrı kayıttır');
update public.audit_checklist_items set evidence_note = 'Yetkili yoktu' where id = pg_temp.satir('Firma', 3);
select lives_ok($$ select public.finish_provider_audit(pg_temp.den('Firma'), null) $$, 'eksik kalmayınca biter');
select results_eq($$ select level::text, count(*)::int from public.findings where audit_id = pg_temp.den('Firma') group by level order by level::text $$, $$ values ('gozlem', 1), ('seviye_1', 1), ('seviye_2', 1) $$, 'her UD için bir NCR, S için yok');
select results_eq($$ select performed_on, report_due_on from public.audits where id = pg_temp.den('Firma') $$, $$ values (public.istanbul_today(), public.business_day_after(public.istanbul_today(), 5)) $$, 'rapor 5 iş günü içinde istenir');
select results_eq($$ select due_date from public.due_items where source_table = 'provider_audits' and state = 'open' and owner_id = 'c7000000-0000-0000-0000-000000000004' $$, $$ values (public.business_day_after(public.istanbul_today(), 5)) $$, 'rapor işi baş denetçidedir');

-- Rapor
select throws_ok($$ select public.submit_provider_report(pg_temp.den('Firma'), '{"summary":"x","representatives":"y"}') $$, '23514', 'Onay ve sözleşme kontrolündeki bütün satırları yanıtlayın', 'kontrol satırları zorunlu');
select lives_ok($$ select public.submit_provider_report(pg_temp.den('Firma'), pg_temp.rapor('İlk özet')) $$, 'denetçi raporu gönderir');
select throws_ok($$ select public.decide_provider_report(pg_temp.den('Firma'), true, null) $$, '42501', null, 'denetçi onaylayamaz');
select pg_temp.kim(1);
select throws_ok($$ select public.decide_provider_report(pg_temp.den('Firma'), false, '') $$, '23514', 'İade gerekçesini yazın', 'iade gerekçe ister');
select lives_ok($$ select public.decide_provider_report(pg_temp.den('Firma'), false, 'Özet kısa') $$, 'Direktör iade eder');
select pg_temp.kim(4);
select is((select report_return_note from public.audits where id = pg_temp.den('Firma')), 'Özet kısa', 'denetçi gerekçeyi görür');
select public.submit_provider_report(pg_temp.den('Firma'), pg_temp.rapor('Tam özet'));
select pg_temp.kim(1);
select throws_ok($$ select public.decide_provider_status(pg_temp.svc('Firma'), jsonb_build_object('status', 'aday', 'note', 'x', 'audit_id', pg_temp.den('Firma')), null) $$, '23514', 'Bu hizmetin onaylı denetim raporu bulunamadı', 'onaysız rapora karar dayanmaz');
reset role;
set local session_replication_role = replica;
update public.provider_services set interval_audit_id = pg_temp.den('Yazili'), interval_reason = 'x' where id = pg_temp.svc('Firma');
set local session_replication_role = origin;
set local role authenticated;
select lives_ok($$ select public.decide_provider_report(pg_temp.den('Firma'), true, null) $$, 'Direktör onaylar');
select is((select interval_audit_id from public.provider_services where id = pg_temp.svc('Firma')), null, 'eski aralık uzatması düşer');
select lives_ok($$ select public.decide_provider_status(pg_temp.svc('Firma'), jsonb_build_object('status', 'aday', 'note', 'Seviye 1 var', 'audit_id', pg_temp.den('Firma')), null) $$, 'karar rapora dayanır, ayrıca belge istenmez');
select results_eq($$ select evaluation_method::text, report_no from public.provider_status_events where service_id = pg_temp.svc('Firma') $$, $$ select 'uzaktan', number from public.audits where id = pg_temp.den('Firma') $$, 'yöntem ve rapor no denetimden gelir');
select lives_ok($$ select public.revise_provider_report(pg_temp.den('Firma'), pg_temp.rapor('Düzeltilmiş özet'), 'Unvan yanlıştı') $$, 'düzeltme yeni revizyondur');
select results_eq($$ select public.provider_report(pg_temp.den('Firma'), 0)->>'summary', public.provider_report(pg_temp.den('Firma'), null)->>'summary' $$, $$ values ('Tam özet', 'Düzeltilmiş özet') $$, 'önceki sürüm değişmez');
select is(jsonb_array_length(public.provider_report(pg_temp.den('Firma'), 0)->'items'), 4, 'raporda bütün maddeler vardır');
select pg_temp.kim(5);
select is(public.provider_report(pg_temp.den('Firma'), null), null, 'personel raporu göremez');

-- Yazılı denetim
select pg_temp.kim(4);
select public.start_audit(pg_temp.den('Yazili'));
update public.audit_checklist_items set result = 'uygun' where audit_id = pg_temp.den('Yazili');
select throws_ok($$ select public.finish_provider_audit(pg_temp.den('Yazili'), null) $$, '23514', 'Yazılı denetimde firmanın doldurduğu F-QM-012 formunu ekleyin', 'yazılı denetim F-QM-012 olmadan bitmez');
select lives_ok($$ select public.add_audit_questionnaire(pg_temp.den('Yazili'), pg_temp.dosya('Yazili')) $$, 'denetçi formu ekler');
select lives_ok($$ select public.finish_provider_audit(pg_temp.den('Yazili'), null) $$, 'form eklenince biter');

-- Kademe 2 eşiği
select pg_temp.kim(3);
select lives_ok($$ select public.report_station_traffic(pg_temp.svc('Seyrek'), 'Son 12 ayda 4 uçuş') $$, 'saha direktörü eşiği bildirir');
reset role;
select is((select owner_id from public.due_items where title like 'Kademe 2 değerlendirmesi%'), 'c7000000-0000-0000-0000-000000000001', 'iş Direktör''e açılır');
-- Boş F-QM-012
set local role authenticated;
select pg_temp.kim(4);
select throws_ok($$ insert into storage.objects (bucket_id, name) values ('provider-forms', 'F-QM-012') $$, '42501', null, 'denetçi boş formu değiştiremez');
select pg_temp.kim(1);
select lives_ok($$ insert into storage.objects (bucket_id, name) values ('provider-forms', 'F-QM-012') $$, 'Direktör boş formu yükler');
select pg_temp.kim(4);
select is((select count(*)::int from storage.objects where bucket_id = 'provider-forms'), 1, 'denetçi boş formu indirebilir');
select * from finish();
rollback;
