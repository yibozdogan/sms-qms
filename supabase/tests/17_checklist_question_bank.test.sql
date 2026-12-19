begin;
select plan(26);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a1700000-0000-0000-0000-000000000001', 'cm@bank.test'),
  ('a1700000-0000-0000-0000-000000000002', 'am@bank.test'),
  ('a1700000-0000-0000-0000-000000000003', 'denetci@bank.test'),
  ('a1700000-0000-0000-0000-000000000004', 'sms@bank.test');
update public.profiles set active = true where id::text like 'a1700000-%';
insert into public.user_roles (user_id, role) values
  ('a1700000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a1700000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('a1700000-0000-0000-0000-000000000003', 'staff'),
  ('a1700000-0000-0000-0000-000000000004', 'post_holder');

-- İki yetki alanı: aynı soru iki otoritenin maddesine bağlanır.
insert into public.authorities (id, code, name) values
  ('b1700000-0000-0000-0000-000000000001', 'TST-TR', 'Test TR'),
  ('b1700000-0000-0000-0000-000000000002', 'TST-EU', 'Test EU');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c1700000-0000-0000-0000-000000000001', 'b1700000-0000-0000-0000-000000000001', 'TR-SMS', 'TR SMS', 'talimat', 'faz_1a'),
  ('c1700000-0000-0000-0000-000000000002', 'b1700000-0000-0000-0000-000000000002', 'EU-ORO', 'EU ORO', 'diger', 'faz_1b');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d1700000-0000-0000-0000-000000000001', 'c1700000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/tr.pdf'),
  ('d1700000-0000-0000-0000-000000000002', 'c1700000-0000-0000-0000-000000000002', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/eu.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e1700000-0000-0000-0000-000000000001', 'd1700000-0000-0000-0000-000000000001', 'Madde 7', 1, 'Politika'),
  ('e1700000-0000-0000-0000-000000000002', 'd1700000-0000-0000-0000-000000000001', 'Ek-1(4)', 2, 'Politika içeriği'),
  ('e1700000-0000-0000-0000-000000000003', 'd1700000-0000-0000-0000-000000000002', 'ORO.GEN.200(a)(2)', 1, 'Safety policy');

-- Soru bankası servis rolüyle (içe aktarma) yüklenir.
insert into public.checklist_questions (id, key, topic, section, sort_order, question, checkpoints, evidence) values
  ('f1700000-0000-0000-0000-000000000001', 'SMS-01', 'SMS', 'A. Politika', 1, 'Emniyet politikası imzalı mı?', 'İmza, tarih', 'İmzalı politika'),
  ('f1700000-0000-0000-0000-000000000002', 'SMS-02', 'SMS', 'A. Politika', 2, 'Politika duyurulmuş mu?', null, null),
  ('f1700000-0000-0000-0000-000000000003', 'SMS-03', 'SMS', 'A. Politika', 3, 'Pasif soru', null, null);
update public.checklist_questions set active = false where key = 'SMS-03';
insert into public.checklist_question_refs (question_id, requirement_id, sort_order, note) values
  ('f1700000-0000-0000-0000-000000000001', 'e1700000-0000-0000-0000-000000000003', 1, 'EASA: politika yıllık gözden geçirilir'),
  ('f1700000-0000-0000-0000-000000000001', 'e1700000-0000-0000-0000-000000000001', 2, null),
  ('f1700000-0000-0000-0000-000000000001', 'e1700000-0000-0000-0000-000000000002', 3, null),
  ('f1700000-0000-0000-0000-000000000002', 'e1700000-0000-0000-0000-000000000001', 1, null);

select throws_ok($$ insert into public.checklist_question_refs (question_id, requirement_id, sort_order)
  values ('f1700000-0000-0000-0000-000000000001', 'e1700000-0000-0000-0000-000000000001', 9) $$,
  '23505', null, 'aynı madde bir soruya iki kez bağlanamaz');
select throws_ok($$ insert into public.checklist_questions (key, topic, sort_order, question) values ('sms 9', 'SMS', 9, 'x') $$,
  '23514', null, 'soru anahtarı büyük harf, rakam ve tire içerir');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);

insert into public.audit_areas (id, code, name, manager_id) values
  ('a1710000-0000-0000-0000-000000000001', 'SMS', 'Emniyet yönetimi', 'a1700000-0000-0000-0000-000000000004');
insert into public.auditor_authorizations (auditor_id, area_id) values
  ('a1700000-0000-0000-0000-000000000003', 'a1710000-0000-0000-0000-000000000001');

select lives_ok($$ insert into public.checklist_questions (key, topic, sort_order, question) values ('SMS-04', 'SMS', 4, 'Elle eklenen soru') $$,
  'uyum yöneticisi bankaya soru ekler');
select throws_ok($$ update public.checklist_questions set topic = 'ERP' where key = 'SMS-04' $$,
  '42501', null, 'soru konusu sonradan değiştirilemez');
select throws_ok($$ update public.checklist_question_refs set requirement_id = 'e1700000-0000-0000-0000-000000000002'
  where question_id = 'f1700000-0000-0000-0000-000000000002' $$,
  '42501', null, 'referansın maddesi değiştirilemez (pasifleştirilip yenisi eklenir)');
select results_eq($$ select regulation_code || ' ' || ref || ' ' || authority_code from public.checklist_question_refs_status
  where question_id = 'f1700000-0000-0000-0000-000000000001' order by sort_order $$,
  $$ values ('EU-ORO ORO.GEN.200(a)(2) TST-EU'), ('TR-SMS Madde 7 TST-TR'), ('TR-SMS Ek-1(4) TST-TR') $$,
  'banka görünümü referansları otoritesiyle sırayla verir');

select throws_ok($$ select public.create_checklist_template('a1710000-0000-0000-0000-000000000001', 'Form', '{}', '{}') $$,
  '23514', 'En az bir soru seçin', 'soru seçilmeden form oluşmaz');
select throws_ok($$ select public.create_checklist_template('a1710000-0000-0000-0000-000000000001', 'Form',
  array['f1700000-0000-0000-0000-000000000003']::uuid[], '{}') $$,
  '23514', null, 'pasif soru forma alınamaz');
select throws_ok($$ select public.create_checklist_template('a1710000-0000-0000-0000-000000000001', 'Form',
  array['f1700000-0000-0000-0000-000000000001']::uuid[], array['YOK']) $$,
  '23514', 'Bilinmeyen otorite: YOK', 'bilinmeyen otorite reddedilir');

-- İlk form: tüm sorular, tüm otoriteler.
select lives_ok($$ select public.create_checklist_template('a1710000-0000-0000-0000-000000000001', 'SMS tüm',
  array['f1700000-0000-0000-0000-000000000002', 'f1700000-0000-0000-0000-000000000001']::uuid[], '{}') $$,
  'uyum yöneticisi bankadan form oluşturur');
select results_eq($$ select i.sort_order, q.key from public.checklist_template_items i
  join public.checklist_templates t on t.id = i.template_id and t.active
  join public.checklist_questions q on q.id = i.question_id order by i.sort_order $$,
  $$ values (1, 'SMS-01'), (2, 'SMS-02') $$, 'form sırası banka sırasıdır');

-- İkinci form yalnız TR referanslarıyla; öncekinin yerine geçer.
select lives_ok($$ select public.create_checklist_template('a1710000-0000-0000-0000-000000000001', 'SMS TR',
  array['f1700000-0000-0000-0000-000000000001', 'f1700000-0000-0000-0000-000000000002']::uuid[], array['TST-TR']) $$,
  'yeni form otorite süzgeciyle oluşur');
select is((select count(*)::int from public.checklist_templates where area_id = 'a1710000-0000-0000-0000-000000000001' and active),
  1, 'sahanın tek etkin formu kalır');
select is((select title from public.checklist_templates where area_id = 'a1710000-0000-0000-0000-000000000001' and active),
  'SMS TR', 'yeni form öncekinin yerine geçer');

select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.create_checklist_template('a1710000-0000-0000-0000-000000000001', 'X',
  array['f1700000-0000-0000-0000-000000000001']::uuid[], '{}') $$,
  '42501', null, 'denetçi form oluşturamaz');
select throws_ok($$ insert into public.checklist_questions (key, topic, sort_order, question) values ('SMS-09', 'SMS', 9, 'x') $$,
  '42501', null, 'denetçi bankaya soru ekleyemez');

select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('a1720000-0000-0000-0000-000000000001', 'a1710000-0000-0000-0000-000000000001', 'plansiz', 'SMS denetimi', public.istanbul_today() + 5, 'a1700000-0000-0000-0000-000000000003');
-- Banka sonradan düzenlenir: form bankadaki güncel metni kullanır.
update public.checklist_questions set question = 'Emniyet politikası sorumlu müdürce imzalı mı?' where key = 'SMS-01';

select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.start_audit('a1720000-0000-0000-0000-000000000001') $$, 'baş denetçi denetimi başlatır');
select results_eq($$ select sort_order, question, checkpoints, evidence_hint from public.audit_checklist_items
  where audit_id = 'a1720000-0000-0000-0000-000000000001' order by sort_order $$,
  $$ values (1, 'Emniyet politikası sorumlu müdürce imzalı mı?'::text, 'İmza, tarih'::text, 'İmzalı politika'::text),
            (2, 'Politika duyurulmuş mu?', null, null) $$,
  'denetim formu bankadaki güncel soru, kontrol noktası ve kanıtla oluşur');
select results_eq($$ select q.ref from public.audit_checklist_item_refs x
  join public.audit_checklist_items i on i.id = x.item_id and i.sort_order = 1
  join public.requirements q on q.id = x.requirement_id
  where i.audit_id = 'a1720000-0000-0000-0000-000000000001' order by x.sort_order $$,
  $$ values ('Madde 7'), ('Ek-1(4)') $$, 'yalnız formun otoritesine ait referanslar kopyalanır');
select is((select q.ref from public.audit_checklist_items i join public.requirements q on q.id = i.requirement_id
  where i.audit_id = 'a1720000-0000-0000-0000-000000000001' and i.sort_order = 1),
  'Madde 7', 'satırın ana maddesi süzgeçten geçen ilk referanstır');
select throws_ok($$ insert into public.audit_checklist_item_refs (item_id, requirement_id, sort_order)
  select id, 'e1700000-0000-0000-0000-000000000003', 5 from public.audit_checklist_items
  where audit_id = 'a1720000-0000-0000-0000-000000000001' limit 1 $$,
  '42501', null, 'denetim referansı elle eklenemez');

-- Bankada sonraki değişiklik başlamış denetimi etkilemez.
select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
update public.checklist_questions set question = 'Değişti' where key = 'SMS-02';
select is((select question from public.audit_checklist_items where audit_id = 'a1720000-0000-0000-0000-000000000001' and sort_order = 2),
  'Politika duyurulmuş mu?', 'banka değişikliği başlamış denetimin formunu değiştirmez');

-- Uyum matrisi: bir satır birden fazla maddeyi kontrol eder.
update public.audit_checklist_items set result = 'uygun' where audit_id = 'a1720000-0000-0000-0000-000000000001';
select lives_ok($$ select public.report_audit('a1720000-0000-0000-0000-000000000001', 'Uygun') $$, 'denetim raporlanır');
select results_eq($$ select regulation_code, ref, checked_count::int from public.requirement_cm_status
  where regulation_code in ('TR-SMS', 'EU-ORO') order by ref $$,
  $$ values ('TR-SMS'::text, 'Ek-1(4)'::text, 1), ('TR-SMS', 'Madde 7', 2) $$,
  'madde özeti tüm referanslardan sayılır; süzülen otorite sayılmaz');

-- Denetimi görmeyen kişi referansları da göremez.
select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal2"}', true);
select ok((select count(*) from public.audit_checklist_item_refs) > 0, 'saha sorumlusu kendi denetiminin referanslarını görür');
reset role;
insert into auth.users (id, email) values ('a1700000-0000-0000-0000-000000000009', 'yabanci@bank.test');
update public.profiles set active = true where id = 'a1700000-0000-0000-0000-000000000009';
insert into public.user_roles (user_id, role) values ('a1700000-0000-0000-0000-000000000009', 'staff');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1700000-0000-0000-0000-000000000009","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.audit_checklist_item_refs), 0, 'ilgisiz personel denetim referanslarını göremez');

select * from finish();
rollback;
