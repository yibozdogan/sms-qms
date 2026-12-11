begin;
select plan(21);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a3000000-0000-0000-0000-000000000001', 'cm@ikinci.test');
update public.profiles set active = true where id = 'a3000000-0000-0000-0000-000000000001';
insert into public.user_roles (user_id, role) values ('a3000000-0000-0000-0000-000000000001', 'compliance_manager');

insert into public.authorities (id, code, name) values ('b3000000-0000-0000-0000-000000000001', 'SHGM-I', 'İkinci Kontrol Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c3000000-0000-0000-0000-000000000001', 'b3000000-0000-0000-0000-000000000001', 'SHT-IKI', 'İkinci Kontrol Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d3000000-0000-0000-0000-000000000001', 'c3000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/iki0.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e3000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Bir'),
  ('e3000000-0000-0000-0000-000000000002', 'd3000000-0000-0000-0000-000000000001', 'Madde 2', 2, 'İki'),
  ('e3000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000001', 'Madde 3', 3, 'Üç'),
  ('e3000000-0000-0000-0000-000000000004', 'd3000000-0000-0000-0000-000000000001', 'Madde 4', 4, 'Dört');
-- Servis rolü: oturumsuz. 1 ve 2 örneklem, 3 ilk ajan uyumsuz, 4 örneklem dışı.
select set_config('request.jwt.claims', '', true);
update public.requirements set ai_check = 'match', ai_checker = 'ajan-1' where id in
  ('e3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000004');
update public.requirements set needs_human_review = true where id in
  ('e3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000002');
update public.requirements set ai_check = 'mismatch', ai_checker = 'ajan-1', ai_check_note = 'Uyuşmuyor'
  where id = 'e3000000-0000-0000-0000-000000000003';

select is((select second_check is null and second_checked_at is null from public.requirements where id = 'e3000000-0000-0000-0000-000000000001'),
  true, 'ikinci kontrol varsayılan olarak boştur');
select is((select review_open::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  3, 'başlangıçta üç madde insan incelemesi bekler');

-- Kullanıcı ikinci kontrolü yazamaz.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ update public.requirements set second_check = 'match', second_checker = 'ben' where id = 'e3000000-0000-0000-0000-000000000001' $$,
  '42501', 'İkinci ajan kontrolü kullanıcı tarafından değiştirilemez', 'kullanıcı ikinci kontrolü yazamaz');
reset role;
select set_config('request.jwt.claims', '', true);

-- Servis rolü insan incelemesi gereken satıra yazabilir; örneklem dışına yazamaz.
select lives_ok($$ update public.requirements set second_check = 'match', second_checker = 'ajan-2' where id = 'e3000000-0000-0000-0000-000000000001' $$,
  'servis rolü örneklem satırına ikinci kontrol yazar');
select ok((select second_checked_at is not null from public.requirements where id = 'e3000000-0000-0000-0000-000000000001'),
  'second_checked_at sunucuda atanır');
select throws_ok($$ update public.requirements set second_check = 'match', second_checker = 'ajan-2' where id = 'e3000000-0000-0000-0000-000000000004' $$,
  '23514', 'İkinci ajan kontrolü yalnızca insan incelemesi gereken maddeye yazılır', 'örneklem dışı satıra ikinci kontrol yazılamaz');
select throws_ok($$ update public.requirements set second_check = 'mismatch', second_checker = 'ajan-2' where id = 'e3000000-0000-0000-0000-000000000002' $$,
  '23514', null, 'uyumsuz ikinci kontrol için not zorunludur');
select is((select review_open::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  2, 'ilk ve ikinci ajan uyumluysa inceleme kapanır');
select is((select second_checked::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  1, 'second_checked sayacı');

-- İkinci ajan uyumsuz: inceleme açık kalır.
update public.requirements set second_check = 'mismatch', second_check_note = 'Kaynakla çelişiyor', second_checker = 'ajan-2'
  where id = 'e3000000-0000-0000-0000-000000000002';
select is((select review_open::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  2, 'ikinci ajan uyumsuzsa inceleme açık kalır');
select is((select second_mismatch::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  1, 'second_mismatch sayacı');

-- Birinci ajan kontrolü yeniden yazılırsa ikinci kontrol sıfırlanır.
update public.requirements set ai_check = 'mismatch', ai_check_note = 'Yeniden kontrol: uyuşmuyor' where id = 'e3000000-0000-0000-0000-000000000001';
select ok((select second_check is null and second_check_note is null and second_checker is null and second_checked_at is null
  from public.requirements where id = 'e3000000-0000-0000-0000-000000000001'), 'ai_check yeniden yazılınca ikinci kontrol sıfırlanır');
update public.requirements set ai_check = 'match', ai_check_note = null where id = 'e3000000-0000-0000-0000-000000000001';

-- Metin değişirse ikinci kontrol sıfırlanır.
update public.requirements set body = 'İki (değişti)' where id = 'e3000000-0000-0000-0000-000000000002';
select ok((select second_check is null and second_checked_at is null and not needs_human_review and ai_check = 'pending'
  from public.requirements where id = 'e3000000-0000-0000-0000-000000000002'), 'metin değişince ikinci kontrol sıfırlanır');

-- Birinci ajan uyumsuz dediyse ikinci ajanın 'uyumlu' sonucu incelemeyi kapatmaz.
update public.requirements set second_check = 'match', second_checker = 'ajan-2' where id = 'e3000000-0000-0000-0000-000000000003';
select ok((select needs_human_review and verification = 'unverified' and not (ai_check = 'match' and second_check is not distinct from 'match')
  from public.requirements where id = 'e3000000-0000-0000-0000-000000000003'), 'ilk ajan uyumsuzsa ikinci ajan uyumlu olsa da inceleme açık kalır');
select cmp_ok((select review_open::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  '>=', 1, 'ilk ajan uyumsuzluğu review_open sayısında kalır');

-- Etkinleştirme: örneklem satırları iki ajanca uyumlu, insan doğrulaması yok.
update public.requirements set ai_check = 'match', ai_checker = 'ajan-1', needs_human_review = true where id = 'e3000000-0000-0000-0000-000000000002';
update public.requirements set ai_check = 'match', ai_check_note = null, needs_human_review = true where id = 'e3000000-0000-0000-0000-000000000003';
update public.requirements set second_check = 'match', second_checker = 'ajan-2'
  where id in ('e3000000-0000-0000-0000-000000000001', 'e3000000-0000-0000-0000-000000000002', 'e3000000-0000-0000-0000-000000000003');
select is((select review_open::int from public.regulation_revision_stats where revision_id = 'd3000000-0000-0000-0000-000000000001'),
  0, 'tüm örneklem iki ajanca uyumluysa açık inceleme kalmaz');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ update public.regulation_revisions set status = 'current' where id = 'd3000000-0000-0000-0000-000000000001' $$,
  'iki ajan uyumluysa insan doğrulaması olmadan revizyon yürürlüğe alınır');
select throws_ok($$ update public.requirements set verification = 'verified' where id = 'e3000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlüğe alınmış revizyonda doğrulama kilitli');
reset role;
select set_config('request.jwt.claims', '', true);
select throws_ok($$ update public.requirements set second_check = 'mismatch', second_check_note = 'x' where id = 'e3000000-0000-0000-0000-000000000001' $$,
  '42501', 'Yürürlüğe alınmış revizyonda doğrulama değiştirilemez', 'yürürlüğe alınmış revizyonda ikinci kontrol kilitli');
select throws_ok($$ update public.requirements set second_check = null where id = 'e3000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlüğe alınmış revizyonda ikinci kontrol silinemez');

-- İkinci ajan uyumsuz kalan revizyon etkinleştirilemez.
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c3000000-0000-0000-0000-000000000002', 'b3000000-0000-0000-0000-000000000001', 'SHT-IK2', 'İkinci Talimat', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d3000000-0000-0000-0000-000000000002', 'c3000000-0000-0000-0000-000000000002', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/ik2.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e3000000-0000-0000-0000-000000000005', 'd3000000-0000-0000-0000-000000000002', 'Madde 1', 1, 'Bir');
update public.requirements set ai_check = 'match', ai_checker = 'ajan-1', needs_human_review = true where id = 'e3000000-0000-0000-0000-000000000005';
update public.requirements set second_check = 'mismatch', second_check_note = 'Çelişiyor', second_checker = 'ajan-2' where id = 'e3000000-0000-0000-0000-000000000005';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd3000000-0000-0000-0000-000000000002' $$,
  '23514', 'İnsan incelemesi bekleyen 1 madde var; revizyon yürürlüğe alınamaz', 'ikinci ajan uyumsuzsa insan onayı gerekir');
reset role;

select * from finish();
rollback;
