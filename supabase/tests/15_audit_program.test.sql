begin;
select plan(36);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a7000000-0000-0000-0000-000000000001', 'cm@dnt.test'),
  ('a7000000-0000-0000-0000-000000000002', 'am@dnt.test'),
  ('a7000000-0000-0000-0000-000000000003', 'denetci@dnt.test'),
  ('a7000000-0000-0000-0000-000000000004', 'ops@dnt.test'),
  ('a7000000-0000-0000-0000-000000000005', 'diger@dnt.test');
update public.profiles set active = true where id::text like 'a7000000-%';
insert into public.user_roles (user_id, role) values
  ('a7000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a7000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('a7000000-0000-0000-0000-000000000003', 'staff'),
  ('a7000000-0000-0000-0000-000000000004', 'post_holder'),
  ('a7000000-0000-0000-0000-000000000005', 'staff');

insert into public.authorities (id, code, name) values ('b7000000-0000-0000-0000-000000000001', 'SHGM-D', 'Test Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c7000000-0000-0000-0000-000000000001', 'b7000000-0000-0000-0000-000000000001', 'SHT-DNT', 'Denetim Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d7000000-0000-0000-0000-000000000001', 'c7000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/d0.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e7000000-0000-0000-0000-000000000001', 'd7000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Bir');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);

insert into public.audit_areas (id, code, name, manager_id) values
  ('f7000000-0000-0000-0000-000000000001', 'OPS', 'Uçuş operasyonu', 'a7000000-0000-0000-0000-000000000004');

select throws_ok($$ insert into public.audit_programs (title, period_start, period_end)
  values ('Kısa', public.istanbul_today(), public.istanbul_today() + 200) $$,
  '23514', null, 'program en az 12 aylık dönemi kapsar');
select lives_ok($$ insert into public.audit_programs (id, title, period_start, period_end)
  values ('a8000000-0000-0000-0000-000000000001', 'Program', public.istanbul_today(), (public.istanbul_today() + interval '1 year' - interval '1 day')::date) $$,
  'uyum yöneticisi 12 aylık program açar');
select is((select status::text from public.audit_programs where id = 'a8000000-0000-0000-0000-000000000001'), 'taslak', 'program taslak başlar');

insert into public.auditor_authorizations (auditor_id, area_id) values
  ('a7000000-0000-0000-0000-000000000003', 'f7000000-0000-0000-0000-000000000001'),
  ('a7000000-0000-0000-0000-000000000004', 'f7000000-0000-0000-0000-000000000001');

select throws_ok($$ insert into public.audits (program_id, area_id, type, title, planned_date, lead_auditor_id)
  values ('a8000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'planli', 'x', public.istanbul_today() + 30, 'a7000000-0000-0000-0000-000000000004') $$,
  '23514', 'Denetçi kendi idari sorumluluğundaki sahayı denetleyemez (SHT-UYUMLULUK İZLEME 9(7))', 'denetçi kendi sahasını denetleyemez');
select throws_ok($$ insert into public.audits (program_id, area_id, type, title, planned_date, lead_auditor_id)
  values ('a8000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'planli', 'x', public.istanbul_today() + 30, 'a7000000-0000-0000-0000-000000000005') $$,
  '23514', 'Baş denetçinin bu sahada denetçi yetkisi yok (SHT-UYUMLULUK İZLEME 9(8))', 'yetkisiz denetçi atanamaz');
select throws_ok($$ insert into public.audits (program_id, area_id, type, title, planned_date, lead_auditor_id)
  values ('a8000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'planli', 'x', public.istanbul_today() + 400, 'a7000000-0000-0000-0000-000000000003') $$,
  '23514', 'Planlanan tarih program dönemi içinde olmalı', 'denetim program dönemi içinde planlanır');
select throws_ok($$ insert into public.audits (area_id, type, title, planned_date, lead_auditor_id)
  values ('f7000000-0000-0000-0000-000000000001', 'planli', 'x', public.istanbul_today() + 30, 'a7000000-0000-0000-0000-000000000003') $$,
  '23514', null, 'planlı denetim programa bağlı olmalı');
select lives_ok($$ insert into public.audits (id, program_id, area_id, type, title, planned_date, lead_auditor_id) values
  ('a9000000-0000-0000-0000-000000000001', 'a8000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'planli', 'OPS yıllık', public.istanbul_today() + 30, 'a7000000-0000-0000-0000-000000000003'),
  ('a9000000-0000-0000-0000-000000000002', 'a8000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'planli', 'OPS ikinci', public.istanbul_today() + 60, 'a7000000-0000-0000-0000-000000000003') $$,
  'uyum yöneticisi yetkili ve bağımsız denetçiyle denetim planlar');
select results_eq($$ select kind::text, owner_id, due_date from public.due_items where source_id = 'a9000000-0000-0000-0000-000000000001' $$,
  $$ values ('audit', 'a7000000-0000-0000-0000-000000000003'::uuid, public.istanbul_today() + 30) $$, 'baş denetçiye vadeli denetim işi açılır');

select throws_ok($$ update public.audits set planned_date = public.istanbul_today() + 40 where id = 'a9000000-0000-0000-0000-000000000001' $$,
  '23514', 'Tarih değişikliği için gerekçe yazın', 'erteleme gerekçe ister');
select throws_ok($$ update public.audits set planned_date = (public.istanbul_today() + 30 + interval '3 months' + interval '1 day')::date, reschedule_reason = 'Uçuş yoğunluğu'
  where id = 'a9000000-0000-0000-0000-000000000001' $$, '23514', null, 'erteleme ilk tarihten en çok 3 ay olabilir');
select lives_ok($$ update public.audits set planned_date = public.istanbul_today() + 45, reschedule_reason = 'Uçuş yoğunluğu'
  where id = 'a9000000-0000-0000-0000-000000000001' $$, 'gerekçeli ve 3 ay içinde yeniden planlama');
select is((select due_date from public.due_items where source_id = 'a9000000-0000-0000-0000-000000000001'), public.istanbul_today() + 45,
  'denetim işinin vadesi yeni tarihe eşitlenir');
select throws_ok($$ select public.start_audit('a9000000-0000-0000-0000-000000000001') $$,
  '23514', 'Programı onaylanmamış denetim başlatılamaz', 'onaysız programın denetimi başlatılamaz');
select throws_ok($$ select public.approve_audit_program('a8000000-0000-0000-0000-000000000001') $$,
  '42501', 'Programı sorumlu müdür onaylar', 'programı uyum yöneticisi onaylayamaz');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.approve_audit_program('a8000000-0000-0000-0000-000000000001') $$, 'sorumlu müdür programı onaylar');
select ok((select count(*) >= 4 and bool_and(owner_id = 'a7000000-0000-0000-0000-000000000001')
  from public.due_items where source_id = 'a8000000-0000-0000-0000-000000000001' and kind = 'authority_report'),
  'her çeyrek için uyum yöneticisine SHGM bildirim işi açılır');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ update public.audit_programs set period_end = period_end + 30 where id = 'a8000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'onaylı programın dönemi değiştirilemez');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.start_audit('a9000000-0000-0000-0000-000000000001') $$,
  '23514', 'Bu saha için etkin kontrol formu yok', 'kontrol formu olmadan denetim başlamaz');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.checklist_templates (id, area_id, title) values ('aa000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'OPS formu');
insert into public.checklist_template_items (template_id, sort_order, requirement_id, question) values
  ('aa000000-0000-0000-0000-000000000001', 1, 'e7000000-0000-0000-0000-000000000001', 'OFP kaptan imzalı mı?'),
  ('aa000000-0000-0000-0000-000000000001', 2, null, 'Yakıt kayıtları tam mı?');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.start_audit('a9000000-0000-0000-0000-000000000001') $$, 'baş denetçi denetimi başlatır');
select results_eq($$ select sort_order, question, requirement_id from public.audit_checklist_items
  where audit_id = 'a9000000-0000-0000-0000-000000000001' order by sort_order $$,
  $$ values (1, 'OFP kaptan imzalı mı?', 'e7000000-0000-0000-0000-000000000001'::uuid), (2, 'Yakıt kayıtları tam mı?', null::uuid) $$,
  'şablon sorular madde bağlantısıyla forma kopyalanır');
update public.audit_checklist_items set result = 'uygun', evidence_note = '10 OFP örneklendi'
 where audit_id = 'a9000000-0000-0000-0000-000000000001' and sort_order = 1;
update public.audit_checklist_items set result = 'uygunsuz', evidence_note = '2 uçuşta kayıt yok'
 where audit_id = 'a9000000-0000-0000-0000-000000000001' and sort_order = 2;
select is((select answered_by from public.audit_checklist_items where audit_id = 'a9000000-0000-0000-0000-000000000001' and sort_order = 2),
  'a7000000-0000-0000-0000-000000000003'::uuid, 'yanıtlayan sunucuda kaydedilir');
select throws_ok($$ select public.report_audit('a9000000-0000-0000-0000-000000000001', 'Özet') $$,
  '23514', 'Bulguya bağlanmamış 1 uygunsuzluk/gözlem var', 'uygunsuzluk bulguya bağlanmadan rapor kapanmaz');
select throws_ok($$ insert into public.findings (source, audit_id, area_id, level, title, description, owner_id) values
  ('denetim', 'a9000000-0000-0000-0000-000000000002', 'f7000000-0000-0000-0000-000000000001', 'seviye_2', 'x', 'y', 'a7000000-0000-0000-0000-000000000004') $$,
  '23514', 'Bulgu yalnız yürütülen denetimde ve denetimin sahasında açılır', 'başlamamış denetime bulgu açılamaz');
select lives_ok($$ insert into public.findings (id, source, audit_id, area_id, level, title, description, owner_id) values
  ('ab000000-0000-0000-0000-000000000001', 'denetim', 'a9000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001',
   'seviye_2', 'Yakıt kayıtları eksik', '2 uçuşta kayıt yok', 'a7000000-0000-0000-0000-000000000004') $$,
  'yönetici olmayan baş denetçi kendi denetiminde bulgu açar');
select is((select audit_number from public.findings_status where id = 'ab000000-0000-0000-0000-000000000001'),
  (select number from public.audits where id = 'a9000000-0000-0000-0000-000000000001'), 'bulgu listesinde denetim numarası görünür');
update public.audit_checklist_items set finding_id = 'ab000000-0000-0000-0000-000000000001'
 where audit_id = 'a9000000-0000-0000-0000-000000000001' and sort_order = 2;
select throws_ok($$ select public.report_audit('a9000000-0000-0000-0000-000000000001', ' ') $$,
  '23514', 'Rapor özeti zorunludur', 'rapor özeti zorunlu');
select lives_ok($$ select public.report_audit('a9000000-0000-0000-0000-000000000001', '1 seviye 2 bulgu') $$, 'denetim raporlanır');
select results_eq($$ select a.status::text, d.state::text from public.audits a join public.due_items d on d.source_id = a.id
  where a.id = 'a9000000-0000-0000-0000-000000000001' $$, $$ values ('raporlandi', 'done') $$, 'rapor sonrası denetim işi tamamlanır');
select throws_ok($$ update public.audit_checklist_items set result = 'uygun' where audit_id = 'a9000000-0000-0000-0000-000000000001' and sort_order = 2 $$,
  '42501', 'Form yalnız yürütülen denetimde doldurulur', 'raporlanmış denetimin formu değiştirilemez');
select throws_ok($$ insert into public.findings (source, audit_id, area_id, level, title, description, owner_id) values
  ('denetim', 'a9000000-0000-0000-0000-000000000001', 'f7000000-0000-0000-0000-000000000001', 'gozlem', 'x', 'y', 'a7000000-0000-0000-0000-000000000004') $$,
  '23514', 'Bulgu yalnız yürütülen denetimde ve denetimin sahasında açılır', 'raporlanmış denetime bulgu açılamaz');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000005","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.audits), 0, 'ilgisiz personel denetimleri görmez');

select set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq($$ select last_audit_on, due_by, interval_status, next_planned_on from public.audit_area_status where code = 'OPS' $$,
  $$ values (public.istanbul_today(), (public.istanbul_today() + interval '24 months')::date, 'ok', public.istanbul_today() + 60) $$,
  'saha durumu: son denetim, 24 ay sınırı ve sonraki plan');
select throws_ok($$ select public.cancel_audit('a9000000-0000-0000-0000-000000000002', '') $$,
  '23514', null, 'iptal gerekçe ister');
select lives_ok($$ select public.cancel_audit('a9000000-0000-0000-0000-000000000002', 'Süreç kaldırıldı') $$, 'planlı denetim gerekçeyle iptal edilir');
select is((select state::text from public.due_items where source_id = 'a9000000-0000-0000-0000-000000000002'), 'cancelled', 'iptalde denetim işi kapanır');

select * from finish();
rollback;
