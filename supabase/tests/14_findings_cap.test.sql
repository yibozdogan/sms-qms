begin;
select plan(48);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a4000000-0000-0000-0000-000000000001', 'cm@blg.test'),
  ('a4000000-0000-0000-0000-000000000002', 'am@blg.test'),
  ('a4000000-0000-0000-0000-000000000003', 'sahip@blg.test'),
  ('a4000000-0000-0000-0000-000000000004', 'diger@blg.test'),
  ('a4000000-0000-0000-0000-000000000005', 'sm@blg.test');
update public.profiles set active = true where id::text like 'a4000000-%';
update public.profiles set manager_id = 'a4000000-0000-0000-0000-000000000002' where id = 'a4000000-0000-0000-0000-000000000003';
insert into public.user_roles (user_id, role) values
  ('a4000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a4000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('a4000000-0000-0000-0000-000000000003', 'post_holder'),
  ('a4000000-0000-0000-0000-000000000004', 'staff'),
  ('a4000000-0000-0000-0000-000000000005', 'safety_manager');

-- Tekrar tespiti için iki revizyonlu bir mevzuat: aynı madde numarası iki revizyonda.
insert into public.authorities (id, code, name) values ('b4000000-0000-0000-0000-000000000001', 'SHGM-B', 'Test Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c4000000-0000-0000-0000-000000000001', 'b4000000-0000-0000-0000-000000000001', 'SHT-BLG', 'Bulgu Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d4000000-0000-0000-0000-000000000001', 'c4000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/b0.pdf'),
  ('d4000000-0000-0000-0000-000000000002', 'c4000000-0000-0000-0000-000000000001', 'Rev.1', '2026-06-01', '/A000_Aeroglobe/10_Mevzuat/b1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e4000000-0000-0000-0000-000000000001', 'd4000000-0000-0000-0000-000000000001', 'Madde 9', 1, 'Dokuz'),
  ('e4000000-0000-0000-0000-000000000002', 'd4000000-0000-0000-0000-000000000002', 'Madde 9', 1, 'Dokuz (yeni)'),
  ('e4000000-0000-0000-0000-000000000003', 'd4000000-0000-0000-0000-000000000002', 'Madde 10', 2, 'On');

set local role authenticated;

-- Uyum yöneticisi
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ insert into public.audit_areas (id, code, name, manager_id) values
  ('f4000000-0000-0000-0000-000000000001', 'OPS', 'Uçuş operasyonu', 'a4000000-0000-0000-0000-000000000003'),
  ('f4000000-0000-0000-0000-000000000002', 'GND', 'Yer hizmetleri', 'a4000000-0000-0000-0000-000000000003') $$,
  'uyum yöneticisi denetim sahası ekler');

select lives_ok($$ insert into public.findings (id, source, area_id, requirement_id, level, title, description, owner_id) values
  ('a5000000-0000-0000-0000-000000000001', 'denetim', 'f4000000-0000-0000-0000-000000000001', 'e4000000-0000-0000-0000-000000000001',
   'seviye_1', 'Uçuş planı imzasız', 'Üç uçuşta OFP kaptan imzası yok', 'a4000000-0000-0000-0000-000000000003') $$,
  'uyum yöneticisi seviye 1 bulgu açar');
select results_eq($$ select status::text, due_date, original_due_date, raised_by, number ~ '^NCR-[0-9]{4}-01$'
  from public.findings where id = 'a5000000-0000-0000-0000-000000000001' $$,
  $$ values ('acik', public.istanbul_today() + 10, public.istanbul_today() + 10, 'a4000000-0000-0000-0000-000000000001'::uuid, true) $$,
  'vade seviye 1 azami süresiyle (10 gün) sunucuda hesaplanır, numara ve açan kişi atanır');
select results_eq($$ select kind::text, owner_id, due_date, state::text from public.due_items where source_id = 'a5000000-0000-0000-0000-000000000001' $$,
  $$ values ('cap', 'a4000000-0000-0000-0000-000000000003'::uuid, public.istanbul_today() + 10, 'open') $$,
  'bulgu için sorumluya vadeli CAP işi açılır');

select throws_ok($$ insert into public.findings (source, area_id, level, title, description, owner_id, due_date) values
  ('denetim', 'f4000000-0000-0000-0000-000000000001', 'seviye_1', 'x', 'y', 'a4000000-0000-0000-0000-000000000003', public.istanbul_today() + 11) $$,
  '23514', 'Vade, seviyenin azami süresini (10 gün) aşamaz', 'seviye 1 vadesi 10 günü aşamaz');
select throws_ok($$ insert into public.findings (source, area_id, level, title, description, owner_id, due_date) values
  ('denetim', 'f4000000-0000-0000-0000-000000000001', 'seviye_2', 'x', 'y', 'a4000000-0000-0000-0000-000000000003', public.istanbul_today() - 1) $$,
  '23514', 'Vade bugünden önce olamaz', 'vade geçmiş tarih olamaz');

select lives_ok($$ insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('a5000000-0000-0000-0000-000000000002', 'uygunsuzluk_raporu', 'f4000000-0000-0000-0000-000000000001', 'gozlem',
   'Brifing odası düzeni', 'İyileştirme önerisi', 'a4000000-0000-0000-0000-000000000003') $$,
  'gözlem vadesiz açılır');
select is((select count(*)::int from public.due_items where source_id = 'a5000000-0000-0000-0000-000000000002'), 0,
  'vadesiz gözlem için vade işi açılmaz');

select lives_ok($$ insert into public.findings (id, source, area_id, requirement_id, level, title, description, owner_id, due_date) values
  ('a5000000-0000-0000-0000-000000000003', 'denetim', 'f4000000-0000-0000-0000-000000000001', 'e4000000-0000-0000-0000-000000000002',
   'seviye_2', 'Uçuş planı imzasız (tekrar)', 'Yine imza yok', 'a4000000-0000-0000-0000-000000000003', public.istanbul_today() + 30) $$,
  'seviye 2 bulgu azami süre içinde elle verilen vadeyle açılır');
select is((select repeat_of_id from public.findings where id = 'a5000000-0000-0000-0000-000000000003'),
  'a5000000-0000-0000-0000-000000000001'::uuid, 'aynı saha ve aynı madde (yeni revizyonda) tekrar eden bulgu olarak bağlanır');
select lives_ok($$ insert into public.findings (id, source, area_id, requirement_id, level, title, description, owner_id) values
  ('a5000000-0000-0000-0000-000000000004', 'denetim', 'f4000000-0000-0000-0000-000000000002', 'e4000000-0000-0000-0000-000000000002',
   'seviye_2', 'Başka saha', 'z', 'a4000000-0000-0000-0000-000000000003') $$, 'başka sahada aynı madde');
select is((select repeat_of_id from public.findings where id = 'a5000000-0000-0000-0000-000000000004'), null,
  'başka sahadaki bulgu tekrar sayılmaz');
select is((select repeat_of_number from public.findings_status where id = 'a5000000-0000-0000-0000-000000000003'),
  (select number from public.findings where id = 'a5000000-0000-0000-0000-000000000001'), 'listede önceki bulgunun numarası görünür');

select throws_ok($$ update public.findings set status = 'kapandi' where id = 'a5000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'durum kolonu doğrudan güncellenemez');
select throws_ok($$ update public.findings set due_date = public.istanbul_today() + 5 where id = 'a5000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'vade doğrudan güncellenemez');

-- Seviye değişimi vadeyi tebliğ gününden yeniden hesaplar.
update public.findings set level = 'seviye_2' where id = 'a5000000-0000-0000-0000-000000000004';
update public.findings set level = 'seviye_1' where id = 'a5000000-0000-0000-0000-000000000004';
select is((select due_date from public.findings where id = 'a5000000-0000-0000-0000-000000000004'), public.istanbul_today() + 10,
  'seviye değişince vade yeni seviyenin azami süresine göre yeniden hesaplanır');
select is((select due_date from public.due_items where source_id = 'a5000000-0000-0000-0000-000000000004' and state = 'open'),
  public.istanbul_today() + 10, 'vade işi bulgu vadesiyle eşitlenir');

-- Diğer personel bulguyu görmez
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.findings), 0, 'ilgisiz personel bulguları görmez');
select throws_ok($$ insert into public.findings (source, area_id, level, title, description, owner_id) values
  ('uygunsuzluk_raporu', 'f4000000-0000-0000-0000-000000000001', 'gozlem', 'x', 'y', 'a4000000-0000-0000-0000-000000000004') $$,
  '42501', null, 'yönetici olmayan personel bulgu açamaz (bu sürümde)');
select throws_ok($$ insert into public.audit_areas (code, name, manager_id) values ('X', 'x', 'a4000000-0000-0000-0000-000000000004') $$,
  '42501', null, 'yönetici olmayan saha ekleyemez');

-- Sorumlu
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.findings), 4, 'sorumlu kendi bulgularını görür');
update public.findings set title = 'değiştirildi' where id = 'a5000000-0000-0000-0000-000000000001';
select is((select title from public.findings where id = 'a5000000-0000-0000-0000-000000000001'), 'Uçuş planı imzasız',
  'sorumlu bulgu içeriğini değiştiremez');
select throws_ok($$ update public.due_items set state = 'done' where source_id = 'a5000000-0000-0000-0000-000000000001' $$,
  '42501', 'Bulgu ve denetim işleri kendi ekranlarından yönetilir', 'bulgu işi Görevlerim''den elle kapatılamaz');

insert into public.corrective_actions (finding_id, root_cause) values ('a5000000-0000-0000-0000-000000000001', 'İmza adımı kontrol listesinde yok');
select throws_ok($$ select public.submit_cap('a5000000-0000-0000-0000-000000000001') $$,
  '23514', 'Kök neden, düzeltme, düzeltici faaliyet, önleyici faaliyet ve hedef tarih zorunludur', 'eksik CAP sunulamaz');
update public.corrective_actions set correction = 'Eksik imzalar tamamlandı', corrective_action = 'Kontrol listesine imza adımı eklendi',
  preventive_action = 'Ekip brifinginde hatırlatma', target_date = public.istanbul_today() + 11
  where finding_id = 'a5000000-0000-0000-0000-000000000001';
select throws_ok($$ select public.submit_cap('a5000000-0000-0000-0000-000000000001') $$,
  '23514', null, 'CAP hedef tarihi bulgu vadesini aşamaz');
update public.corrective_actions set target_date = public.istanbul_today() + 7 where finding_id = 'a5000000-0000-0000-0000-000000000001';
select lives_ok($$ select public.submit_cap('a5000000-0000-0000-0000-000000000001') $$, 'sorumlu CAP sunar');
select is((select status::text from public.findings where id = 'a5000000-0000-0000-0000-000000000001'), 'cap_onay_bekliyor', 'bulgu CAP onayı bekler');
select throws_ok($$ update public.corrective_actions set root_cause = 'x' where finding_id = 'a5000000-0000-0000-0000-000000000001' $$,
  '42501', 'Sunulmuş CAP değiştirilemez', 'sunulmuş CAP değiştirilemez');
select throws_ok($$ select public.review_cap('a5000000-0000-0000-0000-000000000001', true, null) $$,
  '42501', null, 'sorumlu kendi CAP''ini onaylayamaz');

-- Uyum yöneticisi reddeder, sorumlu düzeltir, yönetici onaylar
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.review_cap('a5000000-0000-0000-0000-000000000001', false, ' ') $$,
  '23514', 'Ret gerekçesi zorunludur', 'ret gerekçesiz olamaz');
select lives_ok($$ select public.review_cap('a5000000-0000-0000-0000-000000000001', false, 'Kök neden yüzeysel') $$, 'uyum yöneticisi CAP''i reddeder');
select results_eq($$ select f.status::text, c.status::text from public.findings f join public.corrective_actions c on c.finding_id = f.id
  where f.id = 'a5000000-0000-0000-0000-000000000001' $$, $$ values ('acik', 'reddedildi') $$, 'ret sonrası bulgu açık, CAP düzeltilebilir');

select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
update public.corrective_actions set root_cause = 'OFP onay adımı süreçte tanımlı değil' where finding_id = 'a5000000-0000-0000-0000-000000000001';
select lives_ok($$ select public.submit_cap('a5000000-0000-0000-0000-000000000001') $$, 'düzeltilen CAP yeniden sunulur');

select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.review_cap('a5000000-0000-0000-0000-000000000001', true, null) $$, 'uyum yöneticisi CAP''i onaylar');
select throws_ok($$ select public.verify_finding('a5000000-0000-0000-0000-000000000001', true, 'Tamam') $$,
  '23514', 'Bulgu doğrulama aşamasında değil', 'uygulanmadan doğrulanamaz');

select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.mark_cap_implemented('a5000000-0000-0000-0000-000000000001', 'Rev. kontrol listesi yayımlandı, 5 uçuş örneklendi') $$,
  'sorumlu uygulamayı bildirir');

select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.verify_finding('a5000000-0000-0000-0000-000000000001', true, '10 OFP örneklendi, tümü imzalı') $$,
  'uyum yöneticisi uygulamayı doğrular ve bulguyu kapatır');
select results_eq($$ select f.status::text, f.closed_by, d.state::text from public.findings f
  join public.due_items d on d.source_id = f.id where f.id = 'a5000000-0000-0000-0000-000000000001' $$,
  $$ values ('kapandi', 'a4000000-0000-0000-0000-000000000001'::uuid, 'done') $$, 'bulgu kapanır, CAP işi tamamlanır');
select throws_ok($$ update public.findings set title = 'x' where id = 'a5000000-0000-0000-0000-000000000001' $$,
  '42501', 'Kapanmış bulgu değiştirilemez', 'kapanmış bulgu değiştirilemez');

select lives_ok($$ select public.verify_finding('a5000000-0000-0000-0000-000000000002', true, 'Düzenleme yapıldı') $$,
  'gözlem CAP olmadan gerekçeyle kapatılır');

-- Ek süre (sınırların tamamı 21_extension_rules testinde)
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values
  ('a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 20, 'x') $$,
  '23514', 'İstenen vade mevcut vadeden sonra olmalı', 'ek süre mevcut vadeden sonra olmalı');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('a5000000-0000-0000-0000-000000000003', 'k', 'd', 'f', 'ö', public.istanbul_today() + 30);
select public.submit_cap('a5000000-0000-0000-0000-000000000003');
insert into public.finding_extensions (id, finding_id, requested_due_date, reason) values
  ('a6000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 40, 'Eğitim takvimi');
select throws_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', true, null) $$,
  '42501', null, 'sorumlu kendi ek süresine karar veremez');

select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', true, null) $$,
  '23514', 'Ek süre için önce CAP kabul edilmelidir (P-QM-007 5.10(2))', 'CAP kabul edilmeden ek süre verilmez');
select lives_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', false, 'Önce CAP değerlendirilecek') $$,
  'uyum yöneticisi talebi gerekçeyle reddeder');
select public.review_cap('a5000000-0000-0000-0000-000000000003', true, null);
insert into public.finding_extensions (id, finding_id, requested_due_date, reason) values
  ('a6000000-0000-0000-0000-000000000002', 'a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 45, 'Tedarikçi bekleniyor');
select throws_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000002', true, null) $$,
  '42501', 'Ek süre talebini talep eden kişi onaylayamaz', 'talep eden kişi onaylayamaz');

select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000002', true, null) $$, 'sorumlu müdür ek süreyi onaylar');
select results_eq($$ select f.due_date, f.original_due_date, s.extended, d.due_date from public.findings f
  join public.findings_status s on s.id = f.id join public.due_items d on d.source_id = f.id and d.state = 'open'
  where f.id = 'a5000000-0000-0000-0000-000000000003' $$,
  $$ values (public.istanbul_today() + 45, public.istanbul_today() + 30, true, public.istanbul_today() + 45) $$,
  'vade ve vade işi uzar, ilk vade korunur');

-- aal1 oturum hiçbir şey görmez
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
select is((select count(*)::int from public.findings), 0, 'aal1 oturum bulguları göremez');

select * from finish();
rollback;
