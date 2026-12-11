begin;
select plan(33);

insert into auth.users (id, email) values
  ('a4000000-0000-0000-0000-000000000001', 'cm@oneri.test'),
  ('a4000000-0000-0000-0000-000000000002', 'fc@oneri.test');
update public.profiles set active = true where id in ('a4000000-0000-0000-0000-000000000001', 'a4000000-0000-0000-0000-000000000002');
insert into public.user_roles (user_id, role) values
  ('a4000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a4000000-0000-0000-0000-000000000002', 'flight_crew');

insert into public.authorities (id, code, name) values ('b4000000-0000-0000-0000-000000000001', 'SHGM-O', 'Öneri Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c4000000-0000-0000-0000-000000000001', 'b4000000-0000-0000-0000-000000000001', 'SHT-ONR', 'Öneri Talimatı', 'talimat', 'faz_1a'),
  ('c4000000-0000-0000-0000-000000000002', 'b4000000-0000-0000-0000-000000000001', 'SHT-ESK', 'Eski Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d4000000-0000-0000-0000-000000000001', 'c4000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/onr0.pdf'),
  ('d4000000-0000-0000-0000-000000000002', 'c4000000-0000-0000-0000-000000000001', 'Rev.1', '2026-02-01', '/A000_Aeroglobe/10_Mevzuat/onr1.pdf'),
  ('d4000000-0000-0000-0000-000000000003', 'c4000000-0000-0000-0000-000000000002', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/esk0.pdf'),
  ('d4000000-0000-0000-0000-000000000004', 'c4000000-0000-0000-0000-000000000002', 'Rev.1', '2026-02-01', '/A000_Aeroglobe/10_Mevzuat/esk1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e4000000-0000-0000-0000-000000000001', 'd4000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Bir'),
  ('e4000000-0000-0000-0000-000000000002', 'd4000000-0000-0000-0000-000000000001', 'Madde 2', 2, 'İki'),
  ('e4000000-0000-0000-0000-000000000003', 'd4000000-0000-0000-0000-000000000001', 'ORO.GEN.100(a)', 3, 'Üç'),
  ('e4000000-0000-0000-0000-000000000004', 'd4000000-0000-0000-0000-000000000001', 'ORO.GEN.100(b)', 4, 'Dört'),
  ('e4000000-0000-0000-0000-000000000005', 'd4000000-0000-0000-0000-000000000001', 'Madde_5', 5, 'Beş'),
  ('e4000000-0000-0000-0000-000000000006', 'd4000000-0000-0000-0000-000000000001', 'MaddeX5', 6, 'Altı'),
  ('e4000000-0000-0000-0000-000000000011', 'd4000000-0000-0000-0000-000000000002', 'Madde 1', 1, 'Başka revizyon'),
  ('e4000000-0000-0000-0000-000000000021', 'd4000000-0000-0000-0000-000000000003', 'Madde 1', 1, 'Eski bir'),
  ('e4000000-0000-0000-0000-000000000022', 'd4000000-0000-0000-0000-000000000004', 'Madde 1', 1, 'Eski bir (yeni)');

-- Servis rolü (oturumsuz) taslak revizyona öneri yazabilir.
select set_config('request.jwt.claims', '', true);
select lives_ok($$ update public.requirements set applicability_suggestion = 'applicable', applicability_suggestion_note = 'Operasyonla ilgili', applicability_suggester = 'ajan-u'
  where id in ('e4000000-0000-0000-0000-000000000001', 'e4000000-0000-0000-0000-000000000003', 'e4000000-0000-0000-0000-000000000005', 'e4000000-0000-0000-0000-000000000011') $$,
  'servis rolü taslakta öneri yazar');
select lives_ok($$ update public.requirements set applicability_suggestion = 'not_applicable', applicability_suggestion_note = 'Kargo operasyonu yok', applicability_suggester = 'ajan-u'
  where id in ('e4000000-0000-0000-0000-000000000002', 'e4000000-0000-0000-0000-000000000004') $$,
  'servis rolü uygulanmaz önerisi yazar');
select ok((select applicability_suggested_at is not null from public.requirements where id = 'e4000000-0000-0000-0000-000000000001'),
  'applicability_suggested_at sunucuda atanır');
select is((select applicability::text from public.requirements where id = 'e4000000-0000-0000-0000-000000000001'),
  'undetermined', 'öneri karar değildir: applicability belirsiz kalır');
select throws_ok($$ update public.requirements set applicability_suggestion = 'applicable' where id = 'e4000000-0000-0000-0000-000000000006' $$,
  '23514', null, 'gerekçesiz öneri reddedilir');
select throws_ok($$ update public.requirements set applicability_suggestion = 'undetermined', applicability_suggestion_note = 'x', applicability_suggester = 'a' where id = 'e4000000-0000-0000-0000-000000000006' $$,
  '23514', null, 'öneri yalnız uygulanır ya da uygulanmaz olabilir');
select throws_ok($$ update public.requirements set applicability = 'applicable' where id = 'e4000000-0000-0000-0000-000000000006' $$,
  '42501', null, 'servis rolü uygulanabilirliği kararlaştıramaz');

-- Kullanıcı öneriyi yazamaz.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ update public.requirements set applicability_suggestion = 'applicable', applicability_suggestion_note = 'ben', applicability_suggester = 'ben' where id = 'e4000000-0000-0000-0000-000000000006' $$,
  '42501', 'Uygulanabilirlik önerisi kullanıcı tarafından değiştirilemez', 'kullanıcı öneri yazamaz');
select throws_ok($$ update public.requirements set applicability_suggestion = null where id = 'e4000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'kullanıcı öneriyi silemez');

-- Bölüm (kimlik listesi) onayı: yalnız verilen, karar bekleyen ve önerili satırlar.
select is((select applicability_suggested::int from public.regulation_revision_stats where revision_id = 'd4000000-0000-0000-0000-000000000001'),
  5, 'sayaç: öneri bekleyen');
select is((select suggested_not_applicable::int from public.regulation_revision_stats where revision_id = 'd4000000-0000-0000-0000-000000000001'),
  2, 'sayaç: uygulanmaz önerilen');
select is(public.accept_applicability_suggestions_by_ids('d4000000-0000-0000-0000-000000000001',
  array['e4000000-0000-0000-0000-000000000003', 'e4000000-0000-0000-0000-000000000004', 'e4000000-0000-0000-0000-000000000006', 'e4000000-0000-0000-0000-000000000011']::uuid[]),
  2, 'kimlik listesiyle onay: yalnız o revizyonun önerili satırları (başka revizyon ve önerisiz satır sayılmaz)');
select results_eq($$ select applicability::text, applicability_note, applicability_decided_by, applicability_decided_at is not null
  from public.requirements where id = 'e4000000-0000-0000-0000-000000000004' $$,
  $$ values ('not_applicable', 'Kargo operasyonu yok', 'a4000000-0000-0000-0000-000000000001'::uuid, true) $$,
  'onay gerekçeyi kopyalar, karar veren ve zamanı yazar');
select is((select applicability::text from public.requirements where id = 'e4000000-0000-0000-0000-000000000011'),
  'undetermined', 'başka revizyonun satırı değişmez');
select is(public.accept_applicability_suggestions_by_ids('d4000000-0000-0000-0000-000000000001',
  array['e4000000-0000-0000-0000-000000000003']::uuid[]), 0, 'karara bağlanmış satır yeniden sayılmaz');

-- İnsan kararı ezilmez: Madde 1'i insan "uygulanmaz" yapar, sonra toplu onay.
update public.requirements set applicability = 'not_applicable', applicability_note = 'İnsan kararı' where id = 'e4000000-0000-0000-0000-000000000001';
select is(public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000001', 'Madde'), 2,
  'önek onayı: Madde_5 ve Madde 2 (insan kararı olan Madde 1 hariç); MaddeX5 önerisiz');
select is((select applicability::text || '/' || applicability_note from public.requirements where id = 'e4000000-0000-0000-0000-000000000001'),
  'not_applicable/İnsan kararı', 'toplu onay insan kararını ezmez');
select is(public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000001'), 0, 'bekleyen öneri kalmadı');

-- Önek joker karakterleri kaçırılır: "Madde_" yalnız gerçek alt çizgiyi eşler.
reset role;
select set_config('request.jwt.claims', '', true);
update public.requirements set applicability_suggestion = 'applicable', applicability_suggestion_note = 'x', applicability_suggester = 'a'
  where id in ('e4000000-0000-0000-0000-000000000006');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000001', 'Madde_'), 0,
  'alt çizgi joker sayılmaz (MaddeX5 eşleşmez; Madde_5 zaten karara bağlı)');
select is(public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000001', 'MaddeX'), 1, 'önek eşleşir');

select throws_ok($$ update public.requirements set applicability = 'not_applicable', applicability_note = null where id = 'e4000000-0000-0000-0000-000000000006' $$,
  '23514', null, 'uygulanmaz kararı gerekçe ister');

-- Kararı geri alınca karar veren temizlenir.
update public.requirements set applicability = 'undetermined', applicability_note = null where id = 'e4000000-0000-0000-0000-000000000006';
select ok((select applicability_decided_by is null and applicability_decided_at is null from public.requirements where id = 'e4000000-0000-0000-0000-000000000006'),
  'belirsize dönünce karar veren ve zaman temizlenir');

-- Editör olmayan kullanıcı: RLS satırları güncelletmez, 0 döner.
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select is(public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000001'), 0, 'editör olmayan kullanıcı toplu onayla hiçbir satırı değiştiremez');
reset role;
select set_config('request.jwt.claims', '', true);
select is((select count(*)::int from public.requirements where revision_id = 'd4000000-0000-0000-0000-000000000001' and applicability_decided_by = 'a4000000-0000-0000-0000-000000000002'),
  0, 'editör olmayan kullanıcı karar veren olarak yazılmadı');
select is(has_function_privilege('anon', 'public.accept_applicability_suggestions_by_ids(uuid, uuid[])', 'EXECUTE'), false, 'anon toplu onayı çalıştıramaz');

-- Metin değişince öneri sıfırlanır (taslak, servis rolü).
update public.requirements set body = 'Üç (değişti)' where id = 'e4000000-0000-0000-0000-000000000003';
select ok((select applicability_suggestion is null and applicability_suggestion_note is null and applicability_suggester is null and applicability_suggested_at is null
  from public.requirements where id = 'e4000000-0000-0000-0000-000000000003'), 'metin değişince öneri temizlenir');

-- Yürürlükte: servis rolü öneri yazabilir; eski revizyonda kilitlenir.
update public.requirements set ai_check = 'match', ai_checker = 'ajan' where id in ('e4000000-0000-0000-0000-000000000021', 'e4000000-0000-0000-0000-000000000022', 'e4000000-0000-0000-0000-000000000011');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
update public.regulation_revisions set status = 'current' where id = 'd4000000-0000-0000-0000-000000000003';
reset role;
select set_config('request.jwt.claims', '', true);
select lives_ok($$ update public.requirements set applicability_suggestion = 'applicable', applicability_suggestion_note = 'Yürürlükte öneri', applicability_suggester = 'ajan-u'
  where id = 'e4000000-0000-0000-0000-000000000021' $$, 'servis rolü yürürlükteki revizyona öneri yazar');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
update public.regulation_revisions set status = 'current' where id = 'd4000000-0000-0000-0000-000000000004';
reset role;
select set_config('request.jwt.claims', '', true);
select throws_ok($$ update public.requirements set applicability_suggestion = 'not_applicable', applicability_suggestion_note = 'geç' , applicability_suggester = 'ajan-u'
  where id = 'e4000000-0000-0000-0000-000000000021' $$, '42501', null, 'eski revizyonda öneri kilitli');
select throws_ok($$ update public.requirements set applicability_suggestion = null where id = 'e4000000-0000-0000-0000-000000000021' $$,
  '42501', null, 'eski revizyonda öneri silinemez');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000003') $$, '42501', null,
  'eski revizyonda toplu onay uygulanabilirliği değiştiremez');
reset role;

-- Eklemede öneri alanları sıfırlanır.
select set_config('request.jwt.claims', '', true);
insert into public.requirements (id, revision_id, ref, sort_order, body, applicability_suggestion, applicability_suggestion_note, applicability_suggester)
  values ('e4000000-0000-0000-0000-000000000031', 'd4000000-0000-0000-0000-000000000002', 'Madde 9', 9, 'Dokuz', 'applicable', 'ekleme', 'ajan');
select ok((select applicability_suggestion is null and applicability_suggester is null from public.requirements where id = 'e4000000-0000-0000-0000-000000000031'),
  'eklemede öneri alanları sıfırlanır');

-- Eklemede uygulanabilirlik kararı da yazılamaz (servis rolü dahil).
insert into public.requirements (id, revision_id, ref, sort_order, body, applicability, applicability_note)
  values ('e4000000-0000-0000-0000-000000000032', 'd4000000-0000-0000-0000-000000000002', 'Madde 10', 10, 'On', 'not_applicable', 'ekleme notu');
select ok((select applicability = 'undetermined' and applicability_note is null and applicability_decided_by is null
  from public.requirements where id = 'e4000000-0000-0000-0000-000000000032'), 'eklemede uygulanabilirlik belirsiz, notsuz ve kararı veren boş');

-- Reddedilmiş madde toplu onaya girmez.
update public.requirements set applicability_suggestion = 'applicable', applicability_suggestion_note = 'öneri', applicability_suggester = 'ajan'
  where id = 'e4000000-0000-0000-0000-000000000032';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
update public.requirements set verification = 'rejected', verification_note = 'hatalı' where id = 'e4000000-0000-0000-0000-000000000032';
select public.accept_applicability_suggestions_by_ids('d4000000-0000-0000-0000-000000000002', array['e4000000-0000-0000-0000-000000000032']::uuid[]);
select public.accept_applicability_suggestions('d4000000-0000-0000-0000-000000000002', 'Madde 10');
select is((select applicability::text from public.requirements where id = 'e4000000-0000-0000-0000-000000000032'),
  'undetermined', 'reddedilmiş madde toplu onayda kabul edilmez');
reset role;

select * from finish();
rollback;
