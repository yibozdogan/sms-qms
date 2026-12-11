begin;
select plan(21);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a2000000-0000-0000-0000-000000000001', 'cm@akt.test'),
  ('a2000000-0000-0000-0000-000000000002', 'am@akt.test'),
  ('a2000000-0000-0000-0000-000000000003', 'admin@akt.test');
update public.profiles set active = true where id in (
  'a2000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000002', 'a2000000-0000-0000-0000-000000000003');
insert into public.user_roles (user_id, role) values
  ('a2000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a2000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('a2000000-0000-0000-0000-000000000003', 'admin');

insert into public.authorities (id, code, name) values ('b2000000-0000-0000-0000-000000000001', 'SHGM-T', 'Test Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c2000000-0000-0000-0000-000000000001', 'b2000000-0000-0000-0000-000000000001', 'SHT-AKT', 'Aktivasyon Talimatı', 'talimat', 'faz_1a'),
  ('c2000000-0000-0000-0000-000000000002', 'b2000000-0000-0000-0000-000000000001', 'SHT-YDK', 'Yedek Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d2000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/akt0.pdf'),
  ('d2000000-0000-0000-0000-000000000003', 'c2000000-0000-0000-0000-000000000002', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/ydk0.pdf'),
  ('d2000000-0000-0000-0000-000000000004', 'c2000000-0000-0000-0000-000000000002', 'Rev.1', '2026-02-01', '/A000_Aeroglobe/10_Mevzuat/ydk1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e2000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Bir'),
  ('e2000000-0000-0000-0000-000000000002', 'd2000000-0000-0000-0000-000000000001', 'Madde 2', 2, 'İki'),
  ('e2000000-0000-0000-0000-000000000005', 'd2000000-0000-0000-0000-000000000003', 'Madde 1', 1, 'Yedek bir'),
  ('e2000000-0000-0000-0000-000000000006', 'd2000000-0000-0000-0000-000000000004', 'Madde 1', 1, 'Yedek bir (değişti)');
update public.requirements set ai_check = 'match', ai_checker = 'test-ajan'
 where id in ('e2000000-0000-0000-0000-000000000001', 'e2000000-0000-0000-0000-000000000005', 'e2000000-0000-0000-0000-000000000006');
update public.requirements set ai_check = 'mismatch', ai_checker = 'test-ajan', ai_check_note = 'Metin kaynakla uyuşmuyor'
 where id = 'e2000000-0000-0000-0000-000000000002';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);

select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '23514', 'İnsan incelemesi bekleyen 1 madde var; revizyon yürürlüğe alınamaz', 'insan incelemesi bekleyen madde varken revizyon yürürlüğe alınamaz');
update public.requirements set verification = 'verified' where revision_id = 'd2000000-0000-0000-0000-000000000001';
select lives_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  'tüm maddeler doğrulanınca revizyon yürürlüğe alınır');
select ok((select activated_by = 'a2000000-0000-0000-0000-000000000001' and activated_at is not null
  from public.regulation_revisions where id = 'd2000000-0000-0000-0000-000000000001'), 'yürürlüğe alan kişi ve zaman kaydedilir');
select is((select count(*)::int from public.due_items where source_id = 'd2000000-0000-0000-0000-000000000001'),
  0, 'ilk revizyonda gözden geçirme işi açılmaz');
select throws_ok($$ update public.requirements set body = 'değişmiş' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlükteki revizyonun metni değiştirilemez');
select throws_ok($$ update public.requirements set verification = 'unverified' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlükteki revizyonda doğrulama geri alınamaz');
select lives_ok($$ update public.requirements set applicability = 'applicable' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  'yürürlükteki maddenin uygulanabilirliği belirlenebilir');
select throws_ok($$ update public.regulation_revisions set effective_on = '2030-01-01' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlükteki revizyonun bilgileri değiştirilemez');
select throws_ok($$ update public.regulation_revisions set status = 'superseded' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'revizyon elle eski duruma alınamaz');
select throws_ok($$ insert into public.requirements (revision_id, ref, sort_order, body)
  values ('d2000000-0000-0000-0000-000000000001', 'Madde 3', 3, 'Üç') $$,
  '42501', null, 'yürürlükteki revizyona madde eklenemez');

insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path)
  values ('d2000000-0000-0000-0000-000000000002', 'c2000000-0000-0000-0000-000000000001', 'Rev.1', current_date + 30, '/A000_Aeroglobe/10_Mevzuat/akt1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body, predecessor_id, change) values
  ('e2000000-0000-0000-0000-000000000003', 'd2000000-0000-0000-0000-000000000002', 'Madde 1', 1, 'Bir', 'e2000000-0000-0000-0000-000000000001', 'unchanged'),
  ('e2000000-0000-0000-0000-000000000004', 'd2000000-0000-0000-0000-000000000002', 'Madde 2', 2, 'İki (değişti)', 'e2000000-0000-0000-0000-000000000002', 'modified');
select throws_ok($$ insert into public.requirements (revision_id, ref, sort_order, body, predecessor_id, change)
  values ('d2000000-0000-0000-0000-000000000002', 'Madde 9', 9, 'x', 'e2000000-0000-0000-0000-000000000005', 'modified') $$,
  '23514', 'Önceki madde aynı mevzuatın başka bir revizyonunda olmalı', 'önceki madde aynı mevzuatın başka revizyonunda olmalı');
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000002' $$,
  '23514', 'Ajan kontrolü bitmemiş 2 madde var; revizyon yürürlüğe alınamaz', 'ajan kontrolü bitmeden revizyon yürürlüğe alınamaz');
reset role;
select set_config('request.jwt.claims', '', true); -- servis rolü: oturumsuz (auth.uid() boş)
update public.requirements set ai_check = 'match', ai_checker = 'test-ajan' where revision_id = 'd2000000-0000-0000-0000-000000000002';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000002' $$,
  'ajan kontrolü uyumlu maddelerle yeni revizyon insan onayıyla yürürlüğe alınır');
select results_eq($$ select label, status::text from public.regulation_revisions
  where regulation_id = 'c2000000-0000-0000-0000-000000000001' order by label $$,
  $$ values ('Rev.0', 'superseded'), ('Rev.1', 'current') $$, 'önceki revizyon otomatik olarak eski olur');
select results_eq($$ select owner_id, kind::text, due_date from public.due_items where source_id = 'd2000000-0000-0000-0000-000000000002' $$,
  $$ values ('a2000000-0000-0000-0000-000000000001'::uuid, 'regulation_review', current_date + 30) $$,
  'uyum yöneticisine yürürlük tarihinde vadeli gözden geçirme işi açılır');
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'eski revizyon yeniden yürürlüğe alınamaz');
select throws_ok($$ update public.requirements set applicability = 'not_applicable', applicability_note = 'kapsam dışı' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'eski revizyonda uygulanabilirlik değiştirilemez');

-- Uyum yöneticisi yoksa sorumlu müdür; yürürlük tarihi geçmişse vade bugün + 14.
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000003';
reset role;
delete from public.user_roles where user_id = 'a2000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000004';
select results_eq($$ select owner_id, due_date from public.due_items where source_id = 'd2000000-0000-0000-0000-000000000004' $$,
  $$ values ('a2000000-0000-0000-0000-000000000002'::uuid, current_date + 14) $$,
  'uyum yöneticisi yoksa sorumlu müdüre atanır; geçmiş yürürlükte vade 14 gün sonradır');

-- Gözden geçirecek kimse yoksa yürürlüğe alma reddedilir.
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path)
  values ('d2000000-0000-0000-0000-000000000005', 'c2000000-0000-0000-0000-000000000002', 'Rev.2', '2026-03-01', '/A000_Aeroglobe/10_Mevzuat/ydk2.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body, predecessor_id, change)
  values ('e2000000-0000-0000-0000-000000000007', 'd2000000-0000-0000-0000-000000000005', 'Madde 1', 1, 'Yedek bir (yine)', 'e2000000-0000-0000-0000-000000000006', 'modified');
reset role;
delete from public.user_roles where user_id = 'a2000000-0000-0000-0000-000000000002';
select set_config('request.jwt.claims', '', true); -- servis rolü: oturumsuz (auth.uid() boş)
update public.requirements set ai_check = 'match', ai_checker = 'test-ajan' where id = 'e2000000-0000-0000-0000-000000000007';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000005' $$,
  'P0001', null, 'gözden geçirecek aktif yönetici yoksa revizyon yürürlüğe alınamaz');
reset role;

-- Oturumsuz (auth.uid() boş) yürürlüğe alma reddedilir; kabul edilmiş madde yoksa da reddedilir.
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c2000000-0000-0000-0000-000000000003', 'b2000000-0000-0000-0000-000000000001', 'SHT-RED', 'Ret Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path)
  values ('d2000000-0000-0000-0000-000000000006', 'c2000000-0000-0000-0000-000000000003', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/red0.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body)
  values ('e2000000-0000-0000-0000-000000000008', 'd2000000-0000-0000-0000-000000000006', 'Madde 1', 1, 'Ret');
select set_config('request.jwt.claims', '', true);
update public.requirements set ai_check = 'match', ai_checker = 'test-ajan' where id = 'e2000000-0000-0000-0000-000000000008';
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000006' $$,
  '42501', 'Revizyonu yalnızca oturum açmış bir kişi yürürlüğe alabilir', 'oturumsuz yürürlüğe alma reddedilir');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
update public.requirements set verification = 'rejected', verification_note = 'Kaynakla uyuşmuyor' where id = 'e2000000-0000-0000-0000-000000000008';
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000006' $$,
  '23514', 'Kabul edilmiş madde olmadan revizyon yürürlüğe alınamaz', 'kabul edilmiş madde yoksa revizyon yürürlüğe alınamaz');
reset role;

select * from finish();
rollback;
