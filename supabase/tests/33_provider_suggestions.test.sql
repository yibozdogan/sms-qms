begin;
select plan(61);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('cb000000-0000-0000-0000-000000000001', 'dir@oneri.test'), ('cb000000-0000-0000-0000-000000000002', 'sm@oneri.test'),
  ('cb000000-0000-0000-0000-000000000003', 'saha@oneri.test'), ('cb000000-0000-0000-0000-000000000004', 'denetci@oneri.test'), ('cb000000-0000-0000-0000-000000000005', 'personel@oneri.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.profiles set active = true where id::text like 'cb000000-%';
insert into public.user_roles (user_id, role) values
  ('cb000000-0000-0000-0000-000000000001', 'compliance_manager'), ('cb000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('cb000000-0000-0000-0000-000000000003', 'post_holder'), ('cb000000-0000-0000-0000-000000000004', 'staff'), ('cb000000-0000-0000-0000-000000000005', 'staff');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"cb000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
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
    'lead_auditor_id', 'cb000000-0000-0000-0000-000000000004', 'unscheduled_reason', p_reason)) $$;
-- Geçmişte raporlanmış denetim ve statü: kurallar atlanarak doğrudan yazılır.
create function pg_temp.gecmis(p_name text, p_status text, p_day date, p_method text, p_purpose text default 'periyodik') returns uuid language plpgsql security definer as $$
declare aid uuid := gen_random_uuid();
begin
  set local session_replication_role = replica;
  insert into public.audits (id, number, area_id, type, title, planned_date, original_planned_date, lead_auditor_id, status, started_at, reported_at, report_summary, provider_service_id, purpose, method, performed_on)
  select aid, 'REP-QM-ESKI-' || left(aid::text, 8), s.area_id, 'planli', p_name, p_day, p_day, 'cb000000-0000-0000-0000-000000000004', 'raporlandi', p_day, p_day, 'x', s.id, p_purpose::public.audit_purpose, p_method::public.provider_evaluation_method, p_day
    from public.provider_services s where s.id = pg_temp.svc(p_name);
  update public.provider_services set status = p_status::public.provider_status, status_on = p_day where id = pg_temp.svc(p_name);
  set local session_replication_role = origin;
  return aid;
end $$;
create function pg_temp.bulgu(p_name text, p_level text) returns uuid language sql as $$
  select public.add_provider_finding(pg_temp.svc(p_name), jsonb_build_object('level', p_level, 'title', p_name || ' bulgusu', 'description', 'Açıklama')) $$;
create function pg_temp.oneri(p_name text) returns text language sql security definer as $$
  select r.question || ' ' || r.target || ' ' || (select string_agg(split_part(j->>'key', ':', 1), ',' order by n) from jsonb_array_elements(r.reasons) with ordinality x (j, n))
    from public.provider_suggestion_rows(pg_temp.svc(p_name)) r $$;
create function pg_temp.anahtar(p_name text) returns text[] language sql security definer as $$
  select array(select r.key from public.provider_open_reasons(pg_temp.svc(p_name)) r) $$;
create function pg_temp.is_sayisi(p_name text) returns integer language sql security definer as $$
  select count(*)::int from public.due_items where source_table = 'provider_suggestions' and source_id = pg_temp.svc(p_name) and state = 'open' $$;
create function pg_temp.karar(p_name text, p jsonb) returns void language sql as $$
  select public.decide_provider_suggestion(pg_temp.svc(p_name), jsonb_build_object('note', 'Gerekçe', 'impact', false, 'last_event_id', (select last_event_id from public.provider_services where id = pg_temp.svc(p_name))) || p,
    null, pg_temp.anahtar(p_name)) $$;
create function pg_temp.ret(p_name text, p_note text) returns void language sql as $$ select public.reject_provider_suggestion(pg_temp.svc(p_name), pg_temp.anahtar(p_name), p_note) $$;
create function pg_temp.hizmet(p_name text, p_state text, p_more jsonb default '{}') returns uuid language sql as $$
  select public.add_provider_service(jsonb_build_object('name', p_name, 'country', 'TR', 'city', 'Van', 'service_type', 'dispatch', 'scope', 'Kapsam', 'approval_state', p_state) || p_more) $$;
create function pg_temp.onay(p_name text, p_until date) returns void language sql as $$
  select public.add_provider_approval(pg_temp.svc(p_name), jsonb_build_object('name', 'Ruhsat', 'authority', 'SHGM', 'number', '1', 'valid_until', p_until), pg_temp.dosya(p_name)) $$;
-- İşlem içinde saat durduğu için önceki kararlar bir gün geriye alınır.
create function pg_temp.dun(p_name text) returns void language plpgsql security definer as $$
begin
  set local session_replication_role = replica;
  update public.provider_status_events set created_at = created_at - interval '1 day' where service_id = pg_temp.svc(p_name);
  update public.provider_services set status_on = status_on - 1 where id = pg_temp.svc(p_name);
  set local session_replication_role = origin;
end $$;
create function pg_temp.kapat(p_name text) returns void language plpgsql security definer as $$
begin
  set local session_replication_role = replica;
  update public.findings set status = 'kapandi', closed_at = now(), closure_note = 'x' where provider_service_id = pg_temp.svc(p_name);
  set local session_replication_role = origin;
  perform public.run_provider_rules();
end $$;
create function pg_temp.tara() returns void language sql security definer as $$ select public.run_provider_rules() $$;
create function pg_temp.vade(p_name text, p_day date) returns void language plpgsql security definer as $$
begin
  set local session_replication_role = replica;
  update public.findings set due_date = p_day, original_due_date = p_day, delivered_on = p_day - 90 where provider_service_id = pg_temp.svc(p_name) and status <> 'kapandi';
  set local session_replication_role = origin;
end $$;
set local client_min_messages = warning;
do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"cb000000-0000-0000-0000-000000000003","HS-EGT":"cb000000-0000-0000-0000-000000000003","HS-YER":"cb000000-0000-0000-0000-000000000003","HS-DSP":"cb000000-0000-0000-0000-000000000003"}');

-- İlk değerlendirme
select pg_temp.hizmet('Ilk', 'onaysiz'), pg_temp.hizmet('Otorite', 'otorite_onayli');
select is(pg_temp.oneri('Ilk'), null, 'raporu olmayan aday için öneri yoktur');
select lives_ok($$ select pg_temp.gecmis('Ilk', null, public.istanbul_today() - 5, 'yerinde', 'ilk'), pg_temp.gecmis('Otorite', null, public.istanbul_today() - 5, 'yazili', 'ilk'), pg_temp.tara() $$, 'hazırlık: ilk raporlar');
select is(pg_temp.oneri('Ilk'), 'Onaylı listeye alınsın mı? onayli ilk', 'onaysız ve yerinde olumlu: Onaylı');
select is(pg_temp.oneri('Otorite'), 'Onaylı listeye alınsın mı? aday ilk', 'onay belgesi olmayan aday listeye önerilmez');
select pg_temp.onay('Otorite', public.istanbul_today() + 300);
select is(pg_temp.oneri('Otorite'), 'Onaylı listeye alınsın mı? kosullu ilk', 'belge gelince öneri aynı anda Koşullu olur');
select is(pg_temp.is_sayisi('Otorite'), 1, 'hizmetin tek açık karar işi vardır');
select throws_ok($$ select pg_temp.ret('Ilk', 'x') $$, '23514', 'Bu öneri karar gerektirir; statü kararını kaydedin', 'ilk değerlendirme öneri reddiyle geçilmez');
select throws_ok($$ select public.decide_provider_suggestion(pg_temp.svc('Ilk'), '{"status":"onayli","note":"x"}', null, '{}') $$, '23514', 'Siz bakarken yeni bir neden eklendi; sayfayı yenileyin', 'görülmemiş neden varken karar kaydedilmez');
select lives_ok($$ select pg_temp.karar('Ilk', jsonb_build_object('status', 'onayli', 'audit_id', (select audit_id from public.provider_suggestions(pg_temp.svc('Ilk'))))) $$, 'Direktör öneriyi kabul eder');
select is(pg_temp.oneri('Ilk'), null, 'karar verilince öneri kalkar');
select is(pg_temp.is_sayisi('Ilk'), 0, 'işi de kapanır');

-- Koşullu ve askı: en ağır statü, bütün nedenler, ret
select pg_temp.hizmet('Firma', 'onaysiz');
select pg_temp.gecmis('Firma', 'onayli', public.istanbul_today() - 30, 'yerinde');
select pg_temp.bulgu('Firma', 'seviye_2');
select is(pg_temp.oneri('Firma'), 'Koşullu devam etsin mi? kosullu seviye_2', 'açık Seviye 2: Koşullu');
select public.add_provider_feedback(pg_temp.svc('Firma'), jsonb_build_object('occurred_on', public.istanbul_today(), 'description', 'Uydurma', 'assessment', 'Uydurma'), pg_temp.dosya('Firma'));
select is(pg_temp.oneri('Firma'), 'Koşullu devam etsin mi? kosullu f_fo_024,seviye_2', 'ikinci neden aynı öneride görünür');
select throws_ok($$ select pg_temp.ret('Firma', ' ') $$, '23514', 'Öneriyi neden kabul etmediğinizi yazın', 'ret gerekçe ister');
select pg_temp.kim(3);
select throws_ok($$ select pg_temp.ret('Firma', 'x') $$, '42501', null, 'saha direktörü reddedemez');
select is((select count(*)::int from public.provider_suggestions()), 0, 'saha direktörü önerileri görmez');
select pg_temp.kim(2);
select is((select count(*)::int from public.provider_suggestions(pg_temp.svc('Firma'))), 1, 'sorumlu müdür görür');
select throws_ok($$ select pg_temp.ret('Firma', 'x') $$, '42501', null, 'sorumlu müdür reddedemez');
select pg_temp.kim(1);
select lives_ok($$ select pg_temp.ret('Firma', 'Etkisi yok') $$, 'Direktör gerekçeyle reddeder');
select pg_temp.tara();
select is(pg_temp.oneri('Firma'), null, 'reddedilen neden yeniden sorulmaz');
select is(pg_temp.is_sayisi('Firma'), 0, 'işi kapanır');
select is((select count(*)::int from public.provider_reason_answers where service_id = pg_temp.svc('Firma') and answer = 'ret' and note = 'Etkisi yok'), 2, 'ret, nedenleriyle kayıtta kalır');
select pg_temp.bulgu('Firma', 'seviye_1');
select is(pg_temp.oneri('Firma'), 'Askıya alınsın mı? askida seviye_1', 'yeni neden yeni öneridir');
select is((select urgent from public.provider_suggestions(pg_temp.svc('Firma'))), true, 'Seviye 1 aynı gün karar ister');
select pg_temp.karar('Firma', '{"status":"askida"}');
select is(pg_temp.oneri('Firma'), null, 'askıdaki kayıt için askı yeniden önerilmez');
select pg_temp.dun('Firma');
select pg_temp.kapat('Firma');
select is(pg_temp.oneri('Firma'), 'Askıdan çıksın mı? kosullu aski_kalkti', 'bütün nedenler kalkınca askıdan çıkış önerilir');
reset role;
set local session_replication_role = replica;
update public.provider_services set status_on = public.istanbul_today() - 95 where id = pg_temp.svc('Firma');
update public.provider_status_events set created_at = now() - interval '95 days' where service_id = pg_temp.svc('Firma');
set local session_replication_role = origin;
set local role authenticated;
select is(pg_temp.oneri('Firma'), 'Askıdan çıksın mı? kosullu aski_kalkti', 'çıkabilecek kayıt için listeden çıkarma önerilmez');
select pg_temp.karar('Firma', '{"status":"kosullu"}');
select is(pg_temp.oneri('Firma'), null, 'askıdan önceki denetim Onaylı önerisi doğurmaz');

-- Süresi geçen Seviye 2 ve takip günü
select pg_temp.hizmet('Gecikmis', 'onaysiz');
select pg_temp.gecmis('Gecikmis', 'onayli', public.istanbul_today() - 30, 'yerinde');
select pg_temp.bulgu('Gecikmis', 'seviye_2');
select pg_temp.vade('Gecikmis', public.istanbul_today()), pg_temp.tara();
select is(pg_temp.oneri('Gecikmis'), 'Koşullu devam etsin mi? kosullu seviye_2', 'son günde bulgu henüz gecikmemiştir');
select pg_temp.vade('Gecikmis', public.istanbul_today() - 1), pg_temp.tara(), pg_temp.tara();
select is(pg_temp.oneri('Gecikmis'), 'Askıya alınsın mı? askida gecikme,seviye_2', 'ertesi gün askı önerilir');
select is((select due_date from public.due_items where source_table = 'provider_suggestions' and source_id = pg_temp.svc('Gecikmis') and state = 'open'), public.istanbul_today(), 'işin günü bugüne çekilir');
select throws_ok($$ select pg_temp.ret('Gecikmis', 'x') $$, '23514', null, 'süresi geçen bulgu ret ile geçilmez');
select lives_ok($$ select pg_temp.karar('Gecikmis', jsonb_build_object('status', 'kosullu', 'follow_up_on', public.istanbul_today() + 20)) $$, 'Direktör farklı karar verebilir: koşullu devam');
select pg_temp.tara();
select is(pg_temp.oneri('Gecikmis'), null, 'takip gününe kadar yeniden sorulmaz');
reset role;
set local session_replication_role = replica;
update public.provider_status_events set follow_up_on = public.istanbul_today() where service_id = pg_temp.svc('Gecikmis');
set local session_replication_role = origin;
set local role authenticated;
select pg_temp.tara();
select is(pg_temp.oneri('Gecikmis'), 'Askıya alınsın mı? askida takip', 'takip günü bulgu açıksa karar yeniden açılır');
select is((select count(*)::int from public.due_items where title like 'Koşullu devam kararını gözden geçirin: Gecikmis%' and state = 'open'), 0, 'hatırlatma işinin yerini öneri alır');
select pg_temp.dun('Gecikmis');
select pg_temp.kapat('Gecikmis');
select is(pg_temp.oneri('Gecikmis'), 'Onaylı olsun mu? onayli olumlu,takip', 'bulgu kapanınca Onaylı önerilir');

-- Onay, kayıtlı neden, sözleşme, 90 gün, tekrar
select pg_temp.hizmet('Onay', 'otorite_onayli'), pg_temp.hizmet('Olay', 'onaysiz'), pg_temp.hizmet('Sozlesme', 'onaysiz'), pg_temp.hizmet('Eski', 'onaysiz'), pg_temp.hizmet('Tekrar', 'onaysiz');
select pg_temp.onay('Onay', public.istanbul_today() + 300);
select pg_temp.gecmis(x, 'onayli', public.istanbul_today() - 30, 'yerinde') from unnest(array['Onay', 'Olay', 'Sozlesme', 'Eski', 'Tekrar']) x;
reset role;
set local session_replication_role = replica;
update public.provider_approvals set valid_until = public.istanbul_today() - 3 where service_id = pg_temp.svc('Onay');
set local session_replication_role = origin;
set local role authenticated;
select pg_temp.tara();
select is(pg_temp.oneri('Onay'), null, '10 iş günü dolmadan askı önerilmez');
reset role;
set local session_replication_role = replica;
update public.provider_approvals set valid_until = public.istanbul_today() - 40 where service_id = pg_temp.svc('Onay');
update public.provider_services set contract_ends_on = public.istanbul_today() - 1 where id = pg_temp.svc('Sozlesme');
update public.provider_services set status = 'askida', status_on = public.istanbul_today() - 90 where id = pg_temp.svc('Eski');
set local session_replication_role = origin;
set local role authenticated;
select public.check_provider_approval((select id from public.provider_approvals where service_id = pg_temp.svc('Onay')), 'otorite_sitesi', true, null, pg_temp.dosya('Onay'));
select pg_temp.tara();
select is(pg_temp.oneri('Onay'), 'Askıya alınsın mı? askida onay_belge', 'teyit yapılmış olsa da belge gelmediyse askı önerilir');
select is(pg_temp.oneri('Sozlesme'), 'Listeden çıkarılsın mı? cikarildi sozlesme', 'sözleşmesi biten çıkarma önerisi alır');
select is(pg_temp.oneri('Eski'), 'Listeden çıkarılsın mı? cikarildi aski_90', '90 gün askıda kalan çıkarma önerisi alır');
select public.add_provider_incident(pg_temp.svc('Olay'), jsonb_build_object('kind', 'emniyet_olayi', 'occurred_on', public.istanbul_today(), 'description', 'Uydurma'), null);
select is(pg_temp.oneri('Olay'), 'Askıya alınsın mı? askida kayit', 'ciddi emniyet olayı girilince askı önerilir');
select pg_temp.tara(), pg_temp.tara();
select is((select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id where d.source_table = 'provider_suggestions' and d.source_id = pg_temp.svc('Olay')), 1, 'günlük tarama ikinci bildirim üretmez');
select is((select status::text from public.provider_services where id = pg_temp.svc('Olay')), 'onayli', 'sistem statüyü değiştirmez');
select pg_temp.bulgu('Tekrar', 'seviye_1'), pg_temp.bulgu('Tekrar', 'seviye_1');
reset role;
set local session_replication_role = replica;
update public.findings f set repeat_of_id = o.id from public.findings o
 where f.provider_service_id = pg_temp.svc('Tekrar') and o.provider_service_id = f.provider_service_id and o.number < f.number;
set local session_replication_role = origin;
select is(pg_temp.oneri('Tekrar'), 'Listeden çıkarılsın mı? cikarildi tekrar_s1,seviye_1,seviye_1', 'tekrarlayan Seviye 1: çıkarma, bütün nedenleriyle');
set local role authenticated;
select pg_temp.kim(1);

-- Kademe 3 ve denetim gecikmesi
select pg_temp.hizmet('Seyrek', 'otorite_onayli', '{"service_type":"yer_hizmeti","station":"LTCI","tier":3}');
select public.add_provider_feedback(pg_temp.svc('Seyrek'), jsonb_build_object('occurred_on', public.istanbul_today(), 'description', 'Uydurma', 'assessment', 'Uydurma'), pg_temp.dosya('Seyrek'));
select is(pg_temp.oneri('Seyrek'), 'Kullanılmaz olarak kaydedilsin mi? kullanilmaz f_fo_024', 'Kademe 3''te olumsuz bildirim: Kullanılmaz');
select pg_temp.hizmet('Denetim', 'onaysiz');
select pg_temp.gecmis('Denetim', 'onayli', public.istanbul_today() - 700, 'yerinde');
select pg_temp.tara();
select is(pg_temp.oneri('Denetim'), null, 'geciken denetim statü önerisi doğurmaz (K4)');

-- Bağımsız incelemede çıkan durumlar
select pg_temp.hizmet(x, 'onaysiz') from unnest(array['Gizli', 'Yeniden', 'Mudur', 'Devir']) x;
select pg_temp.gecmis(x, 'onayli', public.istanbul_today() - 30, 'yerinde') from unnest(array['Gizli', 'Yeniden', 'Mudur', 'Devir']) x;
create function pg_temp.olay(p_name text) returns void language sql as $$
  select public.add_provider_incident(pg_temp.svc(p_name), jsonb_build_object('kind', 'emniyet_olayi', 'occurred_on', public.istanbul_today(), 'description', 'Uydurma'), null) $$;
create function pg_temp.olay_kalkti(p_name text) returns void language sql as $$
  select public.resolve_provider_incident((select id from public.provider_incidents where service_id = pg_temp.svc(p_name) and resolved_at is null), 'Kalktı', pg_temp.dosya(p_name)) $$;

-- Öneri doğurmayan neden de görülmeden yanıtlanmaz.
select pg_temp.olay('Gizli');
select pg_temp.karar('Gizli', '{"status":"askida"}');
select pg_temp.bulgu('Gizli', 'seviye_2');
select pg_temp.vade('Gizli', public.istanbul_today() - 1);
select is((select array_agg(split_part(key, ':', 1) order by key) from public.provider_open_reasons(pg_temp.svc('Gizli'))), array['gecikme', 'seviye_2'], 'askıdayken çıkan nedenler karardan önce görünür');
select throws_ok($$ select public.decide_provider_suggestion(pg_temp.svc('Gizli'), jsonb_build_object('status', 'askida', 'note', 'x', 'impact', false, 'last_event_id', (select last_event_id from public.provider_services where id = pg_temp.svc('Gizli'))), null, '{}') $$,
  '23514', 'Siz bakarken yeni bir neden eklendi; sayfayı yenileyin', 'öneri doğurmayan neden görülmeden karar kaydedilmez');
select pg_temp.olay_kalkti('Gizli');
select throws_ok($$ select pg_temp.karar('Gizli', '{"status":"kosullu"}') $$, '23514', 'Koşullu devam için ileri bir takip tarihi girin', 'süresi geçmiş bulguyla askıdan çıkış takip tarihi ister');
select throws_ok($$ select public.decide_provider_status(pg_temp.svc('Gizli'), '{}', null) $$, '42501', null, 'görülen neden denetimi atlanamaz');
select pg_temp.kim(3);
select is((select count(*)::int from public.provider_reason_answers) + (select count(*)::int from public.provider_open_reasons(pg_temp.svc('Gizli'))), 0, 'saha direktörü yanıtlanmış nedenleri de görmez');
select pg_temp.kim(1);

-- Önce koşullu devam denen nedenle sonradan alınan askı.
select pg_temp.olay('Yeniden');
select pg_temp.karar('Yeniden', jsonb_build_object('status', 'kosullu', 'follow_up_on', public.istanbul_today() + 20));
select pg_temp.karar('Yeniden', '{"status":"askida"}');
select pg_temp.dun('Yeniden');
select pg_temp.olay_kalkti('Yeniden');
select is(pg_temp.oneri('Yeniden'), 'Askıdan çıksın mı? kosullu aski_kalkti', 'daha önce yanıtlanmış nedenle alınan askının kalkması da sorulur');

-- Nedenler kalktıktan sonra Sorumlu Müdür'ün kararı.
select pg_temp.olay('Mudur');
select pg_temp.karar('Mudur', '{"status":"askida","impact":true,"impact_note":"x"}');
select pg_temp.dun('Mudur');
select pg_temp.olay_kalkti('Mudur');
select pg_temp.kim(2);
select public.decide_provider_operation(pg_temp.svc('Mudur'), 'karar_surer', 'x', (select last_event_id from public.provider_services where id = pg_temp.svc('Mudur')), null);
select pg_temp.kim(1);
select is(pg_temp.oneri('Mudur'), 'Askıdan çıksın mı? kosullu aski_kalkti', 'Sorumlu Müdür''ün kararı öneriyi düşürmez');

-- Yönetici olmayanın kaydı, açık önerinin başlığını değiştirebilir; görev koruması kaydı geri çevirmez.
select pg_temp.hizmet('Saha', 'onaysiz');
select pg_temp.gecmis('Saha', 'onayli', public.istanbul_today() - 30, 'yerinde');
select pg_temp.bulgu('Saha', 'seviye_2');
select pg_temp.kim(3);
select lives_ok($$ select pg_temp.olay('Saha') $$, 'açık öneri varken saha direktörü olay ekler');
select throws_ok($$ update public.due_items set title = 'x' where owner_id = 'cb000000-0000-0000-0000-000000000003' $$, '42501', null, 'görevin başlığını elle değiştiremez');
select pg_temp.kim(1);

-- Direktör değişince iş yenisine geçer; ikinci açık iş açılamaz.
select pg_temp.olay('Devir');
reset role;
delete from public.user_roles where user_id = 'cb000000-0000-0000-0000-000000000001';
insert into public.user_roles (user_id, role) values ('cb000000-0000-0000-0000-000000000005', 'compliance_manager');
-- Günlük tarama oturumsuz çalışır.
select set_config('request.jwt.claims', '', true);
select pg_temp.tara();
select is((select owner_id from public.due_items where source_table = 'provider_suggestions' and source_id = pg_temp.svc('Devir') and state = 'open'), 'cb000000-0000-0000-0000-000000000005'::uuid, 'açık iş yeni Direktör''e geçer');
select is((select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id where d.source_id = pg_temp.svc('Devir') and n.recipient_id = 'cb000000-0000-0000-0000-000000000005'), 1, 'yeni Direktör bilgilendirilir');
select throws_ok($$ insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date) values ('provider_decision', 'x', 'provider_suggestions', pg_temp.svc('Devir'), 'cb000000-0000-0000-0000-000000000005', public.istanbul_today()) $$, '23505', null, 'hizmetin ikinci açık karar işi olamaz');
select is((select count(*)::int from public.audit_log where table_name = 'provider_reason_answers' and new_data->>'service_id' = pg_temp.svc('Mudur')::text) > 0, true, 'yanıtlar denetim izine yazılır');

-- Hatalı işaretlenen teyit belgesi öneriyi aynı anda değiştirir.
delete from public.user_roles where user_id = 'cb000000-0000-0000-0000-000000000005';
insert into public.user_roles (user_id, role) values ('cb000000-0000-0000-0000-000000000001', 'compliance_manager');
set local role authenticated;
select pg_temp.kim(1);
select pg_temp.hizmet('Belge', 'otorite_onayli');
select pg_temp.onay('Belge', public.istanbul_today() + 300);
select pg_temp.gecmis('Belge', 'onayli', public.istanbul_today() - 30, 'yerinde');
select public.check_provider_approval((select id from public.provider_approvals where service_id = pg_temp.svc('Belge')), 'otorite_sitesi', false, 'x', pg_temp.dosya('Belge'));
select public.void_provider_document((select k.document_id from public.provider_approval_checks k join public.provider_approvals a on a.id = k.approval_id where a.service_id = pg_temp.svc('Belge')), 'Yanlış dosya');
select is(pg_temp.is_sayisi('Belge'), 0, 'dayanağı hatalı çıkan öneri aynı anda kapanır');

select * from finish();
rollback;
