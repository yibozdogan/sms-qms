begin;
select plan(26);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a1000000-0000-0000-0000-000000000001', 'cm@lib.test'),
  ('a1000000-0000-0000-0000-000000000002', 'pilot@lib.test'),
  ('a1000000-0000-0000-0000-000000000003', 'pasif@lib.test');
update public.profiles set active = true
 where id in ('a1000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000002');
insert into public.user_roles (user_id, role) values
  ('a1000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a1000000-0000-0000-0000-000000000002', 'flight_crew'),
  ('a1000000-0000-0000-0000-000000000003', 'compliance_manager');

insert into public.authorities (id, code, name) values
  ('b1000000-0000-0000-0000-000000000001', 'SHGM', 'Sivil Havacılık Genel Müdürlüğü');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c1000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'SHT-TEST', 'Test Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/test.pdf'),
  ('d1000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'Rev.1', '2026-06-01', '/A000_Aeroglobe/10_Mevzuat/test-rev1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body, verification) values
  ('e1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Birinci madde metni', 'verified'),
  ('e1000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000001', 'Madde 2', 2, 'İkinci madde metni', 'unverified');

-- Postgres (auth.uid() boş): içe aktarma ve SQL Editor bu yoldan çalışır.
select is((select verification::text from public.requirements where id = 'e1000000-0000-0000-0000-000000000001'),
  'unverified', 'eklenen madde doğrulanmış gönderilse bile doğrulanmamış başlar');
select throws_ok($$ update public.requirements set verification = 'verified' where id = 'e1000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'oturum açmış kişi olmadan madde doğrulanamaz');
select throws_ok($$ insert into public.regulation_revisions (regulation_id, label, effective_on, source_path)
  values ('c1000000-0000-0000-0000-000000000001', 'Rev.X', '2026-01-01', '/tmp/x.pdf') $$,
  '23514', null, 'kaynak dosya 10_Mevzuat klasöründe olmalı');
select throws_ok($$ insert into public.requirements (revision_id, parent_id, ref, sort_order, body)
  values ('d1000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'x') $$,
  '23514', null, 'üst madde aynı revizyonda olmalı');
select throws_ok($$ update public.requirements set applicability = 'not_applicable' where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'servis rolü uygulanabilirlik kararı veremez (gerekçe kuralı 12 numaralı testte kullanıcıyla sınanır)');
select throws_ok($$ insert into public.regulation_revisions (regulation_id, label, effective_on, source_path, status)
  values ('c1000000-0000-0000-0000-000000000001', 'Rev.Y', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/y.pdf', 'current') $$,
  '42501', null, 'revizyon doğrudan yürürlükte eklenemez');
select throws_ok($$ update public.requirements set ai_check = 'mismatch', ai_checker = 'test-ajan' where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '23514', null, 'uyumsuz ajan kontrolü gerekçe ister');
select lives_ok($$ update public.requirements set ai_check = 'mismatch', ai_checker = 'test-ajan', ai_check_note = 'Kaynakta ikinci cümle eksik'
  where id = 'e1000000-0000-0000-0000-000000000002' $$, 'servis rolü ajan kontrolünü yazar');
select ok((select needs_human_review and ai_checked_at is not null from public.requirements where id = 'e1000000-0000-0000-0000-000000000002'),
  'uyumsuz madde otomatik olarak insan incelemesine gider');
update public.requirements set ai_check = 'match', ai_checker = 'test-ajan' where id = 'e1000000-0000-0000-0000-000000000001';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ update public.requirements set verification = 'verified' where id = 'e1000000-0000-0000-0000-000000000001' $$,
  'uyum yöneticisi maddeyi doğrular');
select ok((select verified_by = 'a1000000-0000-0000-0000-000000000001' and verified_at is not null
  from public.requirements where id = 'e1000000-0000-0000-0000-000000000001'), 'doğrulayan ve sunucu zamanı kaydedilir');
select throws_ok($$ update public.requirements set ai_check = 'match', ai_checker = 'kullanici' where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'kullanıcı ajan kontrolünü değiştiremez');
select throws_ok($$ update public.requirements set verification = 'rejected' where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '23514', null, 'ret gerekçe ister');
select lives_ok($$ update public.requirements set verification = 'rejected', verification_note = 'Ayrıştırma hatası: iki madde birleşmiş'
  where id = 'e1000000-0000-0000-0000-000000000002' $$, 'gerekçeli ret kaydedilir');
select lives_ok($$ update public.requirements set body = 'Düzeltilmiş birinci madde metni' where id = 'e1000000-0000-0000-0000-000000000001' $$,
  'taslakta madde metni düzeltilebilir');
select ok((select verification = 'unverified' and verified_by is null and verified_at is null
                  and ai_check = 'pending' and ai_checked_at is null and not needs_human_review
  from public.requirements where id = 'e1000000-0000-0000-0000-000000000001'), 'metin değişince insan doğrulaması ve ajan kontrolü sıfırlanır');
select results_eq($$ select total::int, verified::int, unverified::int, rejected::int,
                          ai_pending::int, ai_mismatch::int, review_open::int, accepted::int
  from public.regulation_revision_stats where revision_id = 'd1000000-0000-0000-0000-000000000001' $$,
  $$ values (2, 0, 1, 1, 1, 1, 0, 0) $$, 'sayaçlar madde durumlarıyla birebir aynı');
select throws_ok($$ delete from public.requirements where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'kullanıcı madde silemez');
select lives_ok($$ insert into public.regulations (authority_id, code, title, kind, phase)
  values ('b1000000-0000-0000-0000-000000000001', 'SHT-CM', 'CM Talimatı', 'talimat', 'faz_1b') $$,
  'uyum yöneticisi mevzuat ekleyebilir');

select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.requirements where revision_id = 'd1000000-0000-0000-0000-000000000001'),
  2, 'uçuş ekibi kütüphaneyi okuyabilir');
update public.requirements set applicability = 'applicable' where id = 'e1000000-0000-0000-0000-000000000002';
select is((select applicability::text from public.requirements where id = 'e1000000-0000-0000-0000-000000000002'),
  'undetermined', 'uçuş ekibi maddeyi değiştiremez');
select throws_ok($$ insert into public.regulations (authority_id, code, title, kind, phase)
  values ('b1000000-0000-0000-0000-000000000001', 'SHT-P', 'P', 'talimat', 'faz_1b') $$,
  '42501', null, 'uçuş ekibi mevzuat ekleyemez');

select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.requirements), 0, 'pasif kullanıcı kütüphaneyi göremez');

select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
select is((select count(*)::int from public.authorities), 0, 'aal1 oturumu kütüphaneyi göremez');
reset role;

set local role anon;
select throws_ok($$ select 1 from public.requirements $$, '42501', null, 'anon kütüphaneye erişemez');
reset role;

set local role service_role;
select lives_ok($$ delete from public.requirements where id = 'e1000000-0000-0000-0000-000000000002' $$,
  'servis rolü taslak revizyonun maddesini silebilir (yeniden içe aktarma)');
reset role;

select * from finish();
rollback;
