begin;
select plan(40);

insert into auth.users (id, email) values
  ('a5000000-0000-0000-0000-000000000001', 'cm@duzeltme.test'),
  ('a5000000-0000-0000-0000-000000000002', 'fc@duzeltme.test');
update public.profiles set active = true where id in ('a5000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000002');
insert into public.user_roles (user_id, role) values
  ('a5000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a5000000-0000-0000-0000-000000000002', 'flight_crew');

insert into public.authorities (id, code, name) values ('b5000000-0000-0000-0000-000000000001', 'SHGM-D', 'Düzeltme Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c5000000-0000-0000-0000-000000000001', 'b5000000-0000-0000-0000-000000000001', 'SHT-DZT', 'Düzeltme Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d5000000-0000-0000-0000-000000000001', 'c5000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/dzt0.pdf'),
  ('d5000000-0000-0000-0000-000000000002', 'c5000000-0000-0000-0000-000000000001', 'Rev.1', '2026-06-01', '/A000_Aeroglobe/10_Mevzuat/dzt1.pdf');
insert into public.requirements (id, revision_id, parent_id, ref, sort_order, heading, body) values
  ('e5000000-0000-0000-0000-000000000001', 'd5000000-0000-0000-0000-000000000001', null, 'Madde 11', 1, 'MEL', 'MEL esasları.'),
  ('e5000000-0000-0000-0000-000000000002', 'd5000000-0000-0000-0000-000000000001', 'e5000000-0000-0000-0000-000000000001', 'Madde 11(1)', 2, null, 'SHT-MMEL/MEL Talimatı ile düzenlenmiştir.'),
  ('e5000000-0000-0000-0000-000000000003', 'd5000000-0000-0000-0000-000000000001', null, 'Madde 12', 3, 'Yürürlük', 'Yayımı tarihinde yürürlüğe girer.'),
  ('e5000000-0000-0000-0000-000000000011', 'd5000000-0000-0000-0000-000000000002', null, 'Madde 11', 1, 'MEL', 'Taslak metin.');

-- Servis rolü (oturumsuz) ajan kontrolü, ikinci kontrol ve öneriyi yazar.
select set_config('request.jwt.claims', '', true);
update public.requirements set ai_check = 'match', ai_checker = 'ajan-1', applicability_suggestion = 'applicable',
  applicability_suggestion_note = 'Operasyonla ilgili', applicability_suggester = 'ajan-u'
 where revision_id = 'd5000000-0000-0000-0000-000000000001';
update public.requirements set needs_human_review = true where id in ('e5000000-0000-0000-0000-000000000002', 'e5000000-0000-0000-0000-000000000003');
update public.requirements set second_check = 'match', second_checker = 'ajan-2'
 where id in ('e5000000-0000-0000-0000-000000000002', 'e5000000-0000-0000-0000-000000000003');

-- İnsan yürürlüğe alır ve uygulanabilirliğe karar verir.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
update public.regulation_revisions set status = 'current' where id = 'd5000000-0000-0000-0000-000000000001';
update public.requirements set applicability = 'applicable', applicability_note = 'İnsan kararı'
 where revision_id = 'd5000000-0000-0000-0000-000000000001';
reset role;

create temporary table fixed (payload jsonb);
insert into fixed values ('[
  {"ref": "Madde 11", "heading": "MEL", "body": "MEL esasları.", "parent_ref": null},
  {"ref": "Madde 11(1)", "heading": null, "body": "PART-ORO da ilgili kısımda düzenlenmiştir.", "parent_ref": "Madde 11"},
  {"ref": "Madde 12", "heading": "Yürürlük", "body": "Yayımı tarihinde yürürlüğe girer.", "parent_ref": null}
]');
grant select on fixed to authenticated, service_role;
select set_config('test.activated_at', (select activated_at::text from public.regulation_revisions where id = 'd5000000-0000-0000-0000-000000000001'), true);

-- Yetki ve tablo erişimi.
select has_table('public', 'requirement_text_corrections', 'düzeltme kayıt tablosu var');
select is(has_function_privilege('anon', 'public.correct_requirement_texts(uuid, text, jsonb)', 'EXECUTE'), false, 'anon düzeltme fonksiyonunu çalıştıramaz');
select is(has_function_privilege('authenticated', 'public.close_correction_recheck(uuid)', 'EXECUTE'), false, 'yeniden kontrolü yalnız servis rolü kapatır');
select is(has_table_privilege('authenticated', 'public.requirement_text_corrections', 'INSERT'), false, 'authenticated düzeltme tablosuna doğrudan yazamaz');
select is(has_table_privilege('service_role', 'public.requirement_text_corrections', 'INSERT, UPDATE, DELETE'), false, 'servis rolü de düzeltme tablosuna doğrudan yazamaz');

-- Yetkisiz kullanıcı.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a5000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Ayrıştırma hatası', (select payload from fixed)) $$,
  '42501', 'Metin düzeltmesi için kütüphane düzenleme yetkisi gerekir', 'kütüphane editörü olmayan kullanıcı düzeltme yapamaz');

-- Editör: gerekçe, ref kümesi, taslak.
select set_config('request.jwt.claims', '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', '  ', (select payload from fixed)) $$,
  '22023', 'Düzeltme gerekçesi zorunlu', 'gerekçesiz düzeltme reddedilir');
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Gerekçe',
  (select payload - 2 from fixed)) $$,
  '23514', null, 'eksik madde (silme) reddedilir');
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Gerekçe',
  (select payload || '[{"ref": "Madde 13", "heading": null, "body": "Yeni", "parent_ref": null}]'::jsonb from fixed)) $$,
  '23514', null, 'fazla madde (ekleme) reddedilir');
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Gerekçe',
  (select jsonb_set(payload, '{2,ref}', '"Madde 12/A"') from fixed)) $$,
  '23514', null, 'yeniden adlandırma reddedilir');
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Gerekçe',
  (select jsonb_set(payload, '{1,parent_ref}', 'null') from fixed)) $$,
  '23514', null, 'üst madde değişikliği reddedilir');
select throws_ok($$ select public.correct_requirement_texts('d5000000-0000-0000-0000-000000000002', 'Gerekçe',
  '[{"ref": "Madde 11", "heading": "MEL", "body": "Düzeltilmiş taslak", "parent_ref": null}]'::jsonb) $$,
  '42501', 'Taslak revizyon düzeltilmez; npm run import:regulation -- <dosya.json> --replace kullanın', 'taslak revizyon import --replace yoluna yönlendirilir');

-- Guard doğrudan güncellemeyi hâlâ engeller.
select throws_ok($$ update public.requirements set body = 'PART-ORO da ilgili kısımda düzenlenmiştir.' where id = 'e5000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'editör yürürlükteki metni doğrudan değiştiremez');
reset role;
select set_config('request.jwt.claims', '', true);
select throws_ok($$ update public.requirements set body = 'PART-ORO da ilgili kısımda düzenlenmiştir.' where id = 'e5000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'servis rolü de yürürlükteki metni doğrudan değiştiremez');
select throws_ok($$ update public.requirements set ai_check = 'mismatch', ai_check_note = 'x' where id = 'e5000000-0000-0000-0000-000000000003' $$,
  '42501', null, 'düzeltme yokken yürürlükteki revizyonda ajan kontrolü yazılamaz');

-- Başarılı düzeltme (editör).
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Değişiklik talimatı MADDE 4 işlenmemişti', (select payload from fixed)),
  1, 'yalnız değişen madde düzeltilir');
select is((select body from public.requirements where id = 'e5000000-0000-0000-0000-000000000002'),
  'PART-ORO da ilgili kısımda düzenlenmiştir.', 'metin düzeltildi');
select results_eq($$ select ref, old_body, new_body, reason, corrected_by, revision_id from public.requirement_text_corrections $$,
  $$ values ('Madde 11(1)', 'SHT-MMEL/MEL Talimatı ile düzenlenmiştir.', 'PART-ORO da ilgili kısımda düzenlenmiştir.',
             'Değişiklik talimatı MADDE 4 işlenmemişti', 'a5000000-0000-0000-0000-000000000001'::uuid, 'd5000000-0000-0000-0000-000000000001'::uuid) $$,
  'düzeltme kaydı yazılır ve editör okuyabilir');
select results_eq($$ select old_applicability::text, old_applicability_note from public.requirement_text_corrections $$,
  $$ values ('applicable', 'İnsan kararı') $$, 'önceki insan kararı düzeltme kaydında saklanır');
select throws_ok($$ insert into public.requirement_text_corrections (requirement_id, revision_id, ref, old_body, new_body, reason)
  values ('e5000000-0000-0000-0000-000000000003', 'd5000000-0000-0000-0000-000000000001', 'Madde 12', 'a', 'b', 'c') $$,
  '42501', null, 'editör düzeltme kaydını doğrudan yazamaz');
select throws_ok($$ update public.requirement_text_corrections set reason = 'başka' $$,
  '42501', null, 'düzeltme kaydı değiştirilemez');

-- Bağımlı kayıtlar yeniden incelemeye düşer.
select results_eq($$ select ai_check::text, needs_human_review, second_check::text, verification::text, applicability_suggestion::text,
    applicability::text, applicability_note, applicability_decided_by
  from public.requirements where id = 'e5000000-0000-0000-0000-000000000002' $$,
  $$ values ('pending', false, null::text, 'unverified', null::text, 'undetermined', null::text, null::uuid) $$,
  'düzeltilen maddenin ajan kontrolü, ikinci kontrolü, önerisi ve kararı yeniden beklenir');
select results_eq($$ select ai_check::text, needs_human_review, second_check::text, applicability::text, applicability_note, applicability_suggestion::text
  from public.requirements where id = 'e5000000-0000-0000-0000-000000000003' $$,
  $$ values ('match', true, 'match', 'applicable', 'İnsan kararı', 'applicable') $$,
  'değişmeyen maddeye dokunulmaz');
select results_eq($$ select status::text, activated_at::text, effective_on from public.regulation_revisions where id = 'd5000000-0000-0000-0000-000000000001' $$,
  $$ values ('current', current_setting('test.activated_at'), '2026-01-01'::date) $$,
  'revizyon durumu ve etkinleştirme bilgisi değişmez');
reset role;
select ok(exists (select 1 from public.audit_log where table_name = 'requirement_text_corrections' and action = 'INSERT'),
  'düzeltme audit_log''a düşer');
select ok(exists (select 1 from public.audit_log where table_name = 'requirements' and action = 'UPDATE'
                    and record_id = 'e5000000-0000-0000-0000-000000000002' and new_data->>'body' like 'PART-ORO%'),
  'madde güncellemesi audit_log''a düşer');

-- Aynı dosya ikinci kez: değişiklik yok.
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a5000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.correct_requirement_texts('d5000000-0000-0000-0000-000000000001', 'Tekrar', (select payload from fixed)), 0, 'fark yoksa düzeltme yapılmaz');
select is((select count(*)::int from public.requirement_text_corrections), 1, 'fark yoksa kayıt yazılmaz');
select throws_ok($$ update public.requirements set ai_check = 'match', ai_checker = 'ben' where id = 'e5000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'kullanıcı yeniden kontrolde de ajan sonucunu yazamaz');
reset role;

-- Yeniden kontrol: servis rolü ajan sonuçlarını yürürlükteki revizyona yazabilir; sonra kapanır.
select set_config('request.jwt.claims', '', true);
set local role service_role;
select throws_ok($$ insert into public.requirement_text_corrections (requirement_id, revision_id, ref, old_body, new_body, reason)
  values ('e5000000-0000-0000-0000-000000000003', 'd5000000-0000-0000-0000-000000000001', 'Madde 12', 'a', 'b', 'c') $$,
  '42501', null, 'servis rolü düzeltme kaydını doğrudan yazamaz');
select is(public.close_correction_recheck('d5000000-0000-0000-0000-000000000001'), false, 'ajan kontrolü bitmeden yeniden kontrol kapanmaz');
reset role;
select lives_ok($$ update public.requirements set ai_check = 'match', ai_checker = 'ajan-1b', needs_human_review = true where id = 'e5000000-0000-0000-0000-000000000002' $$,
  'servis rolü yeniden kontrolde ilk ajan sonucunu yazar');
select lives_ok($$ update public.requirements set needs_human_review = false where id = 'e5000000-0000-0000-0000-000000000003' $$,
  'yeni örneklem değişmeyen maddeleri de etkileyebilir');
select is(public.close_correction_recheck('d5000000-0000-0000-0000-000000000001'), false, 'açık inceleme varken yeniden kontrol kapanmaz');
select lives_ok($$ update public.requirements set second_check = 'match', second_checker = 'ajan-2b' where id = 'e5000000-0000-0000-0000-000000000002' $$,
  'servis rolü yeniden kontrolde ikinci ajan sonucunu yazar');
select is(public.close_correction_recheck('d5000000-0000-0000-0000-000000000001'), true, 'kontroller bitince yeniden kontrol kapanır');
select ok((select recheck_closed_at is not null from public.requirement_text_corrections), 'kapanış zamanı kaydedilir');
select throws_ok($$ update public.requirements set ai_check = 'mismatch', ai_check_note = 'x' where id = 'e5000000-0000-0000-0000-000000000003' $$,
  '42501', null, 'kapandıktan sonra yürürlükteki revizyonda ajan kontrolü yine kilitli');
select throws_ok($$ update public.requirements set body = 'yeniden' where id = 'e5000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'düzeltmeden sonra da doğrudan metin değişikliği engellenir');

-- Uygulanabilirlik önerisi yeniden yazılır, karar insanın onayını bekler.
select lives_ok($$ update public.requirements set applicability_suggestion = 'applicable', applicability_suggestion_note = 'PART-ORO', applicability_suggester = 'ajan-u'
  where id = 'e5000000-0000-0000-0000-000000000002' $$, 'servis rolü düzeltilen maddeye yeni öneri yazar');

select * from finish();
rollback;
