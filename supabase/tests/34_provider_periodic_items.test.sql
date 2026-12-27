begin;
select plan(11);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('cc000000-0000-0000-0000-000000000001', 'dir@ceyrek.test'), ('cc000000-0000-0000-0000-000000000002', 'sm@ceyrek.test'),
  ('cc000000-0000-0000-0000-000000000003', 'saha@ceyrek.test'), ('cc000000-0000-0000-0000-000000000004', 'denetci@ceyrek.test'), ('cc000000-0000-0000-0000-000000000005', 'personel@ceyrek.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.profiles set active = true where id::text like 'cc000000-%';
insert into public.user_roles (user_id, role) values
  ('cc000000-0000-0000-0000-000000000001', 'compliance_manager'), ('cc000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('cc000000-0000-0000-0000-000000000003', 'post_holder'), ('cc000000-0000-0000-0000-000000000004', 'staff'), ('cc000000-0000-0000-0000-000000000005', 'staff');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"cc000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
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
    'lead_auditor_id', 'cc000000-0000-0000-0000-000000000004', 'unscheduled_reason', p_reason)) $$;
-- Geçmişte raporlanmış denetim ve statü: kurallar atlanarak doğrudan yazılır.
create function pg_temp.gecmis(p_name text, p_status text, p_day date, p_method text, p_purpose text default 'periyodik') returns uuid language plpgsql security definer as $$
declare aid uuid := gen_random_uuid();
begin
  set local session_replication_role = replica;
  insert into public.audits (id, number, area_id, type, title, planned_date, original_planned_date, lead_auditor_id, status, started_at, reported_at, report_summary, provider_service_id, purpose, method, performed_on)
  select aid, 'REP-QM-ESKI-' || left(aid::text, 8), s.area_id, 'planli', p_name, p_day, p_day, 'cc000000-0000-0000-0000-000000000004', 'raporlandi', p_day, p_day, 'x', s.id, p_purpose::public.audit_purpose, p_method::public.provider_evaluation_method, p_day
    from public.provider_services s where s.id = pg_temp.svc(p_name);
  update public.provider_services set status = p_status::public.provider_status, status_on = p_day where id = pg_temp.svc(p_name);
  set local session_replication_role = origin;
  return aid;
end $$;
create function pg_temp.bulgu(p_name text, p_level text) returns uuid language sql as $$
  select public.add_provider_finding(pg_temp.svc(p_name), jsonb_build_object('level', p_level, 'title', p_name || ' bulgusu', 'description', 'Açıklama')) $$;
set local client_min_messages = warning;
do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"cc000000-0000-0000-0000-000000000003","HS-EGT":"cc000000-0000-0000-0000-000000000003","HS-YER":"cc000000-0000-0000-0000-000000000003","HS-DSP":"cc000000-0000-0000-0000-000000000003"}');
insert into public.auditor_authorizations (auditor_id, area_id) select 'cc000000-0000-0000-0000-000000000004', id from public.audit_areas where kind = 'saglayici'
  on conflict (auditor_id, area_id) do update set active = true;
select public.add_provider_service('{"name":"Yakin","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"onaysiz"}');
select public.add_provider_service('{"name":"Uzak","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"onaysiz"}');
select pg_temp.gecmis('Yakin', 'onayli', public.istanbul_today() - 330, 'yerinde');
select pg_temp.gecmis('Uzak', 'onayli', public.istanbul_today() - 30, 'yerinde');
reset role;
create function pg_temp.isler(p_table text) returns integer language sql security definer as $$ select count(*)::int from public.due_items where source_table = p_table and state = 'open' and owner_id::text like 'cc000000-%' $$;
grant execute on function pg_temp.isler(text) to authenticated;

-- Planlanmamış denetim
select public.run_provider_rules(), public.run_provider_rules();
select results_eq($$ select source_id, due_date, owner_id from public.due_items where source_table = 'provider_audit_due' and state = 'open' and owner_id::text like 'cc000000-%' $$,
  $$ select pg_temp.svc('Yakin'), public.provider_audit_due(pg_temp.svc('Yakin')), 'cc000000-0000-0000-0000-000000000001'::uuid $$, 'son tarihine 90 gün kalan denetim Direktör''e tek iş olur');
update public.provider_services set status = 'askida' where id = pg_temp.svc('Yakin');
select is(pg_temp.isler('provider_audit_due'), 0, 'hizmet askıya alınınca planlama işi aynı anda kapanır');
update public.provider_services set status = 'onayli' where id = pg_temp.svc('Yakin');
set local role authenticated;
select pg_temp.kim(1);
select throws_ok($$ update public.due_items set state = 'done' where source_table = 'provider_audit_due' $$, '42501', 'Sağlayıcı işleri firma sayfasından yönetilir', 'iş elle kapatılmaz');
select lives_ok($$ select pg_temp.planla('Yakin', 'periyodik', 'yerinde', public.istanbul_today() + 10) $$, 'Direktör denetimi planlar');
select is(pg_temp.isler('provider_audit_due'), 0, 'plan yapılınca iş aynı anda kapanır');

-- Üç aylık rapor
reset role;
select is(pg_temp.isler('provider_quarter'), 0, 'biten çeyrekte karar yoksa rapor işi açılmaz');
set local session_replication_role = replica;
insert into public.provider_status_events (service_id, new_status, decided_as, note, article, decided_by, created_at)
values (pg_temp.svc('Yakin'), 'onayli', 'direktor', 'x', 'x', 'cc000000-0000-0000-0000-000000000001', now() - interval '100 days');
delete from public.due_items where source_table = 'provider_quarter';
set local session_replication_role = origin;
select public.run_provider_rules(), public.run_provider_rules();
select is(pg_temp.isler('provider_quarter'), 1, 'rapor işi bir kez açılır');
select is((select right(source_id::text, 12) from public.due_items where source_table = 'provider_quarter'), to_char(date_trunc('quarter', public.istanbul_today()) - interval '3 months', 'YYYY"0000000"Q'), 'iş kendi dönemini taşır');
select results_eq($$ select owner_id, due_date from public.due_items where source_table = 'provider_quarter' $$, $$ values ('cc000000-0000-0000-0000-000000000002'::uuid, public.istanbul_today() + 14) $$, 'iş sorumlu müdüre gider');
set local role authenticated;
select pg_temp.kim(2);
select lives_ok($$ update public.due_items set state = 'done' where source_table = 'provider_quarter' $$, 'sorumlu müdür okuduğunu işaretler');
reset role;
select public.run_provider_rules();
select is(pg_temp.isler('provider_quarter'), 0, 'kapanan rapor aynı çeyrekte yeniden açılmaz');

select * from finish();
rollback;
