begin;
select plan(40);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c5000000-0000-0000-0000-000000000001', 'dir@sag.test'), ('c5000000-0000-0000-0000-000000000002', 'sm@sag.test'),
  ('c5000000-0000-0000-0000-000000000003', 'cam@sag.test'), ('c5000000-0000-0000-0000-000000000005', 'personel@sag.test');
-- Yerel veritabanındaki gerçek hesaplar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.profiles set active = true where id::text like 'c5000000-%';
insert into public.user_roles (user_id, role) values
  ('c5000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c5000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c5000000-0000-0000-0000-000000000003', 'post_holder'), ('c5000000-0000-0000-0000-000000000005', 'staff');
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"c5000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
create function pg_temp.svc(p_name text) returns uuid language sql security definer as $$
  select s.id from public.provider_services s join public.service_providers p on p.id = s.provider_id where p.name = p_name order by s.created_at desc limit 1 $$;
create function pg_temp.dosya(p_name text) returns jsonb language plpgsql security definer as $$
declare path text := (select s.provider_id from public.provider_services s where s.id = pg_temp.svc(p_name)) || '/' || gen_random_uuid() || '.pdf';
begin
  insert into storage.objects (bucket_id, name, metadata) values ('provider-documents', path, '{"size": 10, "mimetype": "application/pdf"}');
  return jsonb_build_object('path', path, 'name', 'belge.pdf');
end $$;
create function pg_temp.karar(p_name text, p jsonb, p_belge boolean default false) returns void language sql as $$
  select public.decide_provider_status(pg_temp.svc(p_name),
    jsonb_build_object('note', 'Gerekçe', 'last_event_id', (select last_event_id from public.provider_services where id = pg_temp.svc(p_name))) || p,
    case when p_belge then pg_temp.dosya(p_name) end) $$;
create function pg_temp.sm(p_name text, p_decision text, p_belge boolean default false) returns void language sql as $$
  select public.decide_provider_operation(pg_temp.svc(p_name), p_decision, 'Gerekçe', (select last_event_id from public.provider_services where id = pg_temp.svc(p_name)),
    case when p_belge then pg_temp.dosya(p_name) end) $$;
create function pg_temp.degerlendirme(p_status text, p_method text) returns jsonb language sql as $$
  select jsonb_build_object('status', p_status, 'method', p_method, 'evaluated_on', public.istanbul_today(), 'report_no', 'REP-QM-2027-01') $$;

do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;

-- Ekran kararı decide_provider_suggestion ile verir; bu dosya altındaki kuralı doğrudan dener.
grant execute on function public.decide_provider_status(uuid, jsonb, jsonb) to authenticated;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"c5000000-0000-0000-0000-000000000003","HS-EGT":"c5000000-0000-0000-0000-000000000003","HS-YER":"c5000000-0000-0000-0000-000000000003","HS-DSP":"c5000000-0000-0000-0000-000000000003"}');
select public.add_provider_service('{"name":"MRO","country":"TR","city":"İstanbul","service_type":"bakim","scope":"Hat bakımı","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Dispatch","country":"TR","city":"İstanbul","service_type":"dispatch","scope":"Uçuş planlama","approval_state":"onaysiz"}');
select public.add_provider_service('{"name":"Seyrek","country":"TR","city":"Van","service_type":"yer_hizmeti","station":"LTCI","tier":3,"scope":"Yer","approval_state":"otorite_onayli"}');

select throws_ok($$ select pg_temp.karar('MRO', pg_temp.degerlendirme('kosullu', 'yazili'), true) $$, '23514', 'Geçerli onay belgesi yok veya onayın geçerliliği teyit edilmedi', 'onay belgesi olmadan listeye alınmaz');
select public.add_provider_approval(pg_temp.svc('MRO'), jsonb_build_object('name', 'Part-145', 'authority', 'EASA', 'number', '1', 'valid_until', public.istanbul_today() + 100), pg_temp.dosya('MRO'));
select throws_ok($$ select pg_temp.karar('MRO', '{"status":"kosullu"}') $$, '23514', null, 'değerlendirme belgesi olmadan karar verilmez');
select throws_ok($$ select pg_temp.karar('MRO', pg_temp.degerlendirme('onayli', 'yerinde'), true) $$, '23514', null, 'otorite onaylı sağlayıcı önce Koşullu olur');
select throws_ok($$ select pg_temp.karar('MRO', pg_temp.degerlendirme('kosullu', 'rapor'), true) $$, '23514', null, 'rapor kaydı yoksa rapora dayanılamaz');
select lives_ok($$ select pg_temp.karar('MRO', pg_temp.degerlendirme('kosullu', 'yazili'), true) $$, 'yazılı değerlendirmeyle Koşullu olur');
select is(public.provider_service_listed(pg_temp.svc('MRO')), false, 'bakım sözleşmesi SHGM onayı almadan listede görünmez');
select results_eq($$ select public.provider_service_blocks(pg_temp.svc('MRO')) $$, $$ values (array['sozlesme_onayi']) $$, 'nedeni sözleşme onayıdır');
select throws_ok($$ select public.save_provider_contract(pg_temp.svc('MRO'), jsonb_build_object('no', 'S-1', 'authority_approved_on', public.istanbul_today()), null, null) $$, '23514', null, 'SHGM onayı belgesiz girilemez');
select public.save_provider_contract(pg_temp.svc('MRO'), jsonb_build_object('no', 'S-1', 'authority_approved_on', public.istanbul_today(), 'started_on', '2027-01-10'), pg_temp.dosya('MRO'), pg_temp.dosya('MRO'));
select is(public.provider_service_listed(pg_temp.svc('MRO')), true, 'SHGM onayı girilince listeye girer');
select is((select next_evaluation_on from public.provider_register where name = 'MRO'), '2028-01-10'::date, 'yerinde denetim hizmet başlangıcından 12 ay sonra');
select throws_ok($$ select pg_temp.karar('MRO', pg_temp.degerlendirme('onayli', 'yazili'), true) $$, '23514', null, 'yazılı denetimle Onaylı olunmaz');
select lives_ok($$ select pg_temp.karar('MRO', pg_temp.degerlendirme('onayli', 'uzaktan'), true) $$, 'canlı görüntülü denetimle Onaylı olur');
select throws_ok($$ select public.decide_provider_status(pg_temp.svc('MRO'), '{"status":"kosullu","note":"x"}', null) $$, '23514', 'Bu kayıt için arada başka bir karar verildi; sayfayı yenileyin', 'eski ekrandan verilen karar reddedilir');

select throws_ok($$ select pg_temp.karar('Dispatch', pg_temp.degerlendirme('kosullu', 'yazili'), true) $$, '23514', null, 'onaysız sağlayıcı yazılı denetimle listeye alınmaz');
select lives_ok($$ select pg_temp.karar('Dispatch', pg_temp.degerlendirme('onayli', 'yerinde'), true) $$, 'onaysız sağlayıcı yerinde denetimle doğrudan Onaylı olur');
select throws_ok($$ select pg_temp.karar('Seyrek', pg_temp.degerlendirme('kosullu', 'yazili'), true) $$, '23514', null, 'Kademe 3 onaylı listeye girmez');
select lives_ok($$ select pg_temp.karar('Seyrek', '{"status":"kullanilmaz","impact":false}') $$, 'Kademe 3 Kullanılmaz olur');

-- K10: etki yoksa sorumlu müdüre gitmez, varsa aynı gün gider.
select throws_ok($$ select pg_temp.karar('Dispatch', '{"status":"askida"}') $$, '23514', null, 'operasyona etki yanıtlanmadan askıya alınmaz');
select lives_ok($$ select pg_temp.karar('Dispatch', '{"status":"askida","impact":false}') $$, 'Direktör askıya alır');
select lives_ok($$ select pg_temp.karar('MRO', '{"status":"askida","impact":true,"impact_note":"Başka MRO yok"}') $$, 'etkisi olan askı da hemen geçerlidir');
reset role;
select results_eq($$ select d.title, d.due_date from public.due_items d where d.kind = 'provider_decision' and d.state = 'open' and d.owner_id = 'c5000000-0000-0000-0000-000000000002' $$,
  $$ values ('Operasyon kararı: MRO (Hat bakımı)', public.istanbul_today()) $$, 'sorumlu müdüre yalnız etkisi olan karar aynı gün gider');
select is((select count(*)::int from public.notifications where recipient_id = 'c5000000-0000-0000-0000-000000000002'), 1, 'bildirimi de tektir');
select isnt((select count(*)::int from public.notifications where recipient_id = 'c5000000-0000-0000-0000-000000000003' and reason = 'provider_decision'), 0, 'saha direktörü kararlardan haberdar olur');
set local role authenticated;
select throws_ok($$ select pg_temp.sm('MRO', 'gecici_onlem', true) $$, '42501', null, 'operasyon kararını Direktör veremez');
select pg_temp.kim(2);
select throws_ok($$ select pg_temp.karar('MRO', '{"status":"kosullu"}') $$, '42501', null, 'statü kararını sorumlu müdür veremez');
select throws_ok($$ select pg_temp.sm('Dispatch', 'karar_surer') $$, '23514', null, 'etkisi olmayan karar sorumlu müdüre gelmez');
select throws_ok($$ select pg_temp.sm('MRO', 'gecici_onlem') $$, '23514', null, 'geçici önlem risk değerlendirmesi ister');
select lives_ok($$ select pg_temp.sm('MRO', 'gecici_onlem', true) $$, 'sorumlu müdür geçici önlem koyar');
select pg_temp.kim(5);
select results_eq($$ select name, temporary_measure from public.approved_provider_list() $$, $$ values ('MRO', true) $$, 'personel yalnız listedekini, geçici önlem notuyla görür');
select is((select count(*)::int from public.provider_register), 0, 'personel F-QM-010 kaydını göremez');
select pg_temp.kim(1);
select lives_ok($$ select pg_temp.karar('Dispatch', '{"status":"kosullu"}') $$, 'askıdan çıkışa Direktör karar verir');
select throws_ok($$ select pg_temp.karar('Dispatch', '{"status":"kosullu"}') $$, '23514', 'Koşullu devam için ileri bir takip tarihi girin', 'koşullu devam takip tarihi ister');
select lives_ok($$ select pg_temp.karar('Dispatch', jsonb_build_object('status', 'kosullu', 'follow_up_on', public.istanbul_today() + 30)) $$, 'Direktör koşullu devam kararı verir');
select is((select due_date from public.due_items where title like 'Koşullu devam%' and state = 'open'), public.istanbul_today() + 30, 'takip günü Direktör''e iş olur');
select throws_ok($$ update public.due_items set state = 'done' where title like 'Koşullu devam%' $$, '42501', 'Sağlayıcı işleri firma sayfasından yönetilir', 'takip işi elle kapatılamaz');
select throws_ok($$ select pg_temp.karar('Dispatch', '{"status":"kullanilmaz","impact":false}') $$, '23514', 'Bu statüden seçilen statüye geçilemez', 'tanımsız geçiş reddedilir');
select lives_ok($$ select pg_temp.karar('Dispatch', '{"status":"cikarildi","impact":false}') $$, 'listeden çıkarma Direktör kararıdır');
select is((select count(*)::int from public.due_items where title like 'Koşullu devam%' and state = 'open'), 0, 'yeni karar takip işini kapatır');
select throws_ok($$ select pg_temp.karar('Dispatch', '{"status":"kosullu"}') $$, '23514', null, 'çıkarılan kayıt yeniden açılmaz');
select lives_ok($$ select public.add_provider_service(jsonb_build_object('provider_id', (select id from public.service_providers where name = 'Dispatch'), 'service_type', 'dispatch', 'scope', 'Uçuş planlama', 'approval_state', 'onaysiz')) $$, 'yeni ilk değerlendirme açılabilir');
select * from finish();
rollback;
