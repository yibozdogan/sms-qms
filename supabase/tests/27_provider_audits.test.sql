begin;
select plan(37);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c7000000-0000-0000-0000-000000000001', 'dir@den.test'), ('c7000000-0000-0000-0000-000000000002', 'sm@den.test'),
  ('c7000000-0000-0000-0000-000000000003', 'saha@den.test'), ('c7000000-0000-0000-0000-000000000004', 'denetci@den.test'), ('c7000000-0000-0000-0000-000000000005', 'personel@den.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.profiles set active = true where id::text like 'c7000000-%';
insert into public.user_roles (user_id, role) values
  ('c7000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c7000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c7000000-0000-0000-0000-000000000003', 'post_holder'), ('c7000000-0000-0000-0000-000000000004', 'staff'), ('c7000000-0000-0000-0000-000000000005', 'staff');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"c7000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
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
    'lead_auditor_id', 'c7000000-0000-0000-0000-000000000004', 'unscheduled_reason', p_reason)) $$;
-- Geçmişte raporlanmış denetim ve statü: kurallar atlanarak doğrudan yazılır.
create function pg_temp.gecmis(p_name text, p_status text, p_day date, p_method text, p_purpose text default 'periyodik') returns uuid language plpgsql security definer as $$
declare aid uuid := gen_random_uuid();
begin
  set local session_replication_role = replica;
  insert into public.audits (id, number, area_id, type, title, planned_date, original_planned_date, lead_auditor_id, status, started_at, reported_at, report_summary, provider_service_id, purpose, method, performed_on)
  select aid, 'REP-QM-ESKI-' || left(aid::text, 8), s.area_id, 'planli', p_name, p_day, p_day, 'c7000000-0000-0000-0000-000000000004', 'raporlandi', p_day, p_day, 'x', s.id, p_purpose::public.audit_purpose, p_method::public.provider_evaluation_method, p_day
    from public.provider_services s where s.id = pg_temp.svc(p_name);
  update public.provider_services set status = p_status::public.provider_status, status_on = p_day where id = pg_temp.svc(p_name);
  set local session_replication_role = origin;
  return aid;
end $$;
create function pg_temp.bulgu(p_name text, p_level text) returns uuid language sql as $$
  select public.add_provider_finding(pg_temp.svc(p_name), jsonb_build_object('level', p_level, 'title', p_name || ' bulgusu', 'description', 'Açıklama')) $$;
do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"c7000000-0000-0000-0000-000000000003","HS-EGT":"c7000000-0000-0000-0000-000000000003","HS-YER":"c7000000-0000-0000-0000-000000000003","HS-DSP":"c7000000-0000-0000-0000-000000000003"}');
insert into public.auditor_authorizations (auditor_id, area_id) select 'c7000000-0000-0000-0000-000000000004', id from public.audit_areas where kind = 'saglayici'
  on conflict (auditor_id, area_id) do update set active = true;
select public.add_provider_service('{"name":"Aday","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Onaysiz","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"onaysiz"}');
select public.add_provider_service('{"name":"Onayli","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Kosullu","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Gecikmis","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select public.add_provider_service('{"name":"Seyrek","country":"TR","city":"Van","service_type":"yer_hizmeti","scope":"Kapsam","approval_state":"otorite_onayli","station":"LTCI","tier":3}');

select public.add_provider_service('{"name":"Asim","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"otorite_onayli"}');
select pg_temp.gecmis('Asim', 'onayli', public.istanbul_today() - 800, 'yerinde');
select lives_ok($$ select pg_temp.gecmis('Onayli', 'onayli', public.istanbul_today() - 300, 'uzaktan') $$, 'hazırlık: geçmiş denetim');
select pg_temp.gecmis('Kosullu', 'kosullu', public.istanbul_today() - 30, 'yazili', 'ilk');
select pg_temp.gecmis('Gecikmis', 'onayli', public.istanbul_today() - 500, 'yerinde');

-- Son tarih
select is(public.provider_audit_due(pg_temp.svc('Onayli')), (public.istanbul_today() - 300 + interval '12 months')::date, 'son denetimden 12 ay sonra');
select is(public.provider_audit_due(pg_temp.svc('Aday')), null, 'adayın periyodik son tarihi yoktur');
select is((select next_evaluation_on from public.provider_register where name = 'Onayli'), public.provider_audit_due(pg_temp.svc('Onayli')), 'F-QM-010 aynı tarihi gösterir');
select is((select last_evaluated_on from public.provider_register where name = 'Onayli'), public.istanbul_today() - 300, 'son değerlendirme denetimden gelir');

-- Yöntem
select throws_ok($$ select pg_temp.planla('Onaysiz', 'ilk', 'yazili', public.istanbul_today()) $$, '23514', 'Onaysız sağlayıcıda yazılı denetim yapılmaz (P-QM-013 5.3(3), 5.6(4))', 'onaysızda ilk değerlendirme yazılı olmaz');
select lives_ok($$ select pg_temp.planla('Aday', 'ilk', 'yazili', public.istanbul_today()) $$, 'otorite onaylıda ilk değerlendirme yazılı olabilir');
select throws_like($$ select pg_temp.planla('Kosullu', 'periyodik', 'yazili', public.istanbul_today() + 10) $$, 'Onaylı statü için%', 'Koşullu''dan Onaylı''ya geçiş yazılı olmaz');
select is(public.provider_audit_method_error(pg_temp.svc('Onayli'), 'periyodik', 'yazili'), null, 'dört koşul sağlanınca yazılı seçilebilir');
select pg_temp.bulgu('Onayli', 'seviye_2');
select matches(public.provider_audit_method_error(pg_temp.svc('Onayli'), 'periyodik', 'yazili'), 'Açık bulgu', 'açık bulgu yazılıyı engeller');
select pg_temp.gecmis('Gecikmis', 'onayli', public.istanbul_today() - 400, 'yazili');
select matches(public.provider_audit_method_error(pg_temp.svc('Gecikmis'), 'periyodik', 'yazili'), 'üst üste', 'iki dönem üst üste yazılı olmaz');

-- Planlama
select throws_like($$ select pg_temp.planla('Onayli', 'periyodik', 'yerinde', public.provider_audit_due(pg_temp.svc('Onayli')) + 1) $$, 'Periyodik denetim son tarihten%', 'son tarihten sonraya planlanmaz');
select lives_ok($$ select pg_temp.planla('Onayli', 'periyodik', 'yerinde', public.provider_audit_due(pg_temp.svc('Onayli'))) $$, 'son tarihe planlanır');
select throws_ok($$ select pg_temp.planla('Onayli', 'periyodik', 'yerinde', public.istanbul_today() + 1) $$, '23505', null, 'aynı hizmet için ikinci periyodik plan açılmaz');
select lives_ok($$ select pg_temp.planla('Gecikmis', 'periyodik', 'yerinde', public.istanbul_today() + 20) $$, 'süresi geçmişse de planlanabilir');
select throws_ok($$ select pg_temp.planla('Seyrek', 'ilk', 'yazili', public.istanbul_today()) $$, '23514', 'Bu hizmet kaydı için denetim planlanmaz', 'Kademe 3 denetlenmez');
select throws_ok($$ select pg_temp.planla('Onayli', 'plansiz', 'uzaktan', public.istanbul_today()) $$, '23514', 'Plansız denetimin nedenini seçin (P-QM-013 5.6(5))', 'plansızda neden zorunlu');
select throws_ok($$ insert into public.audits (area_id, type, title, planned_date, lead_auditor_id) select id, 'tedarikci', 'x', public.istanbul_today(), 'c7000000-0000-0000-0000-000000000004' from public.audit_areas where code = 'HS-DSP' $$,
  '23514', 'Sağlayıcı denetimi Hizmet sağlayıcılar modülünden planlanır', 'hizmet kaydı olmadan sağlayıcı denetimi açılmaz');
select pg_temp.kim(3);
select throws_ok($$ select pg_temp.planla('Kosullu', 'periyodik', 'yerinde', public.istanbul_today()) $$, '42501', null, 'saha direktörü plan yapamaz');
select pg_temp.kim(5);
select throws_ok($$ select public.provider_audit_method_error(pg_temp.svc('Kosullu'), 'periyodik', 'yazili') $$, '42501', null, 'personel yöntem kuralından bulgu bilgisi çıkaramaz');
select is(public.provider_audit_due(pg_temp.svc('Kosullu')), null, 'personel denetim tarihini alamaz');
select pg_temp.kim(1);

-- Değişiklik, başlatma, iptal
select throws_ok($$ select public.start_audit(pg_temp.den('Gecikmis')) $$, '23514', null, 'planlanan gün gelmeden başlamaz');
select throws_ok($$ select public.change_provider_audit(pg_temp.den('Gecikmis'), jsonb_build_object('planned_date', public.istanbul_today() + 30, 'method', 'yerinde', 'lead_auditor_id', 'c7000000-0000-0000-0000-000000000004')) $$, '23514', 'Tarih değişikliği için gerekçe yazın', 'gerekçesiz erteleme yok');
select throws_like($$ select public.change_provider_audit(pg_temp.den('Gecikmis'), jsonb_build_object('planned_date', public.istanbul_today() + 150, 'method', 'yerinde', 'lead_auditor_id', 'c7000000-0000-0000-0000-000000000004', 'reason', 'x')) $$, '%en çok 3 ay%', 'ilk tarihten 3 ay sınırı');
select throws_ok($$ select public.cancel_audit(pg_temp.den('Gecikmis'), 'gerek kalmadı') $$, '23514', null, 'nedensiz iptal yok');
select throws_ok($$ select public.cancel_provider_audit(pg_temp.den('Gecikmis'), 'vazgecildi', 'x') $$, '23514', null, 'tanımsız iptal nedeni reddedilir');
select lives_ok($$ select public.cancel_provider_audit(pg_temp.den('Gecikmis'), 'mucbir_sebep', 'Havalimanı kapalı') $$, 'üç nedenden biriyle iptal edilir');
select lives_ok($$ select pg_temp.planla('Gecikmis', 'periyodik', 'yerinde', public.istanbul_today() + 5) $$, 'iptalden sonra yeniden planlanır');
-- 3 aylık süre de geçmiş denetim
reset role;
set local session_replication_role = replica;
update public.audits set planned_date = public.istanbul_today() - 120, original_planned_date = public.istanbul_today() - 120 where id = pg_temp.den('Gecikmis');
set local session_replication_role = origin;
set local role authenticated;
select lives_ok($$ select public.change_provider_audit(pg_temp.den('Gecikmis'), jsonb_build_object('planned_date', public.istanbul_today() + 3, 'method', 'yerinde', 'lead_auditor_id', 'c7000000-0000-0000-0000-000000000004', 'reason', 'Vize gecikti')) $$, '3 ay geçmişse gerekçeyle planlanır');
reset role;
select is((select count(*)::int from public.due_items where owner_id = 'c7000000-0000-0000-0000-000000000002' and title like '3 ay içinde yapılamayan%'), 1, 'sorumlu müdür bilgilendirilir');
set local role authenticated;

-- 24 aya uzatma
select throws_like($$ select public.extend_provider_interval(pg_temp.svc('Onayli'), true, 'x') $$, '%açık bulgu varken%', 'açık bulgu varken uzatılmaz');
select throws_ok($$ select public.extend_provider_interval(pg_temp.svc('Gecikmis'), false, 'x') $$, '23514', null, 'düşük risk teyidi olmadan uzatılmaz');
select lives_ok($$ select public.extend_provider_interval(pg_temp.svc('Gecikmis'), true, 'Risk düşük, az uçuş') $$, 'koşullar sağlanınca uzatılır');
select is(public.provider_audit_due(pg_temp.svc('Gecikmis')), (public.istanbul_today() - 400 + interval '24 months')::date, 'son tarih 24 aya çıkar');
-- 24 ay sınırı
reset role;
select public.run_provider_rules(); select public.run_provider_rules();
select is((select count(*)::int from public.due_items where title like 'Mevzuat sınırı aşıldı: Asim%' and owner_id = 'c7000000-0000-0000-0000-000000000002'), 1, '24 ay aşımı sorumlu müdüre bir kez bildirilir');
select is((select count(*)::int from public.due_items where title like 'Mevzuat sınırı aşıldı%'), 1, 'sınırı aşmayan bildirilmez');
select is((select status::text from public.provider_services where id = pg_temp.svc('Asim')), 'onayli', 'statü değişmez');
select * from finish();
rollback;
