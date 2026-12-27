begin;
select plan(15);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('ca000000-0000-0000-0000-000000000001', 'dir@one.test'), ('ca000000-0000-0000-0000-000000000002', 'sm@one.test'),
  ('ca000000-0000-0000-0000-000000000003', 'saha@one.test'), ('ca000000-0000-0000-0000-000000000004', 'denetci@one.test'), ('ca000000-0000-0000-0000-000000000005', 'personel@one.test');
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
delete from public.user_roles;
update public.profiles set active = true where id::text like 'ca000000-%';
insert into public.user_roles (user_id, role) values
  ('ca000000-0000-0000-0000-000000000001', 'compliance_manager'), ('ca000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('ca000000-0000-0000-0000-000000000003', 'post_holder'), ('ca000000-0000-0000-0000-000000000004', 'staff'), ('ca000000-0000-0000-0000-000000000005', 'staff');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"ca000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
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
do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;
set local role authenticated;
select pg_temp.kim(1);
select public.setup_provider_areas('{"HS-MRO":"ca000000-0000-0000-0000-000000000003","HS-EGT":"ca000000-0000-0000-0000-000000000003","HS-YER":"ca000000-0000-0000-0000-000000000003","HS-DSP":"ca000000-0000-0000-0000-000000000003"}');
select public.add_provider_service('{"name":"Firma","country":"TR","city":"Van","service_type":"dispatch","scope":"Kapsam","approval_state":"onaysiz"}');
reset role;
set local session_replication_role = replica;
update public.provider_services set status = 'onayli', status_on = public.istanbul_today() - 10 where id = pg_temp.svc('Firma');
set local session_replication_role = origin;
set local role authenticated;
create function pg_temp.kayit(p_kind text, p_day date) returns uuid language sql as $$
  select public.add_provider_incident(pg_temp.svc('Firma'), jsonb_build_object('kind', p_kind, 'occurred_on', p_day, 'description', 'Uydurma olay'), null) $$;

select is((select listed from public.provider_register where name = 'Firma'), true, 'başlangıçta listededir');
select throws_ok($$ select pg_temp.kayit('erisim_reddi', public.istanbul_today() + 1) $$, '23514', 'Olay tarihini girin; ileri bir gün olamaz', 'ileri tarihli olay girilmez');
select throws_ok($$ select pg_temp.kayit('baska', public.istanbul_today()) $$, '23514', null, 'tanımsız neden girilmez');
select throws_ok($$ insert into public.provider_incidents (service_id, kind, occurred_on, description) values (pg_temp.svc('Firma'), 'erisim_reddi', public.istanbul_today(), 'x') $$, '42501', null, 'tabloya doğrudan yazılmaz');
select pg_temp.kim(4);
select throws_ok($$ select pg_temp.kayit('erisim_reddi', public.istanbul_today()) $$, '42501', null, 'yetkisiz personel kayıt giremez');
select pg_temp.kim(3);
select lives_ok($$ select pg_temp.kayit('erisim_reddi', public.istanbul_today()) $$, 'sahanın direktörü kayıt girer');
select is((select count(*)::int from unnest(public.provider_service_blocks(pg_temp.svc('Firma'))) b where b like 'erisim_reddi:%'), 1, 'neden kodu türü taşır');
select is((select listed from public.provider_register where name = 'Firma'), false, 'hizmet aynı anda listeden düşer');
select is((select status::text from public.provider_register where name = 'Firma'), 'onayli', 'statü kendiliğinden değişmez');
select throws_ok($$ select public.resolve_provider_incident(id, 'Kalktı', pg_temp.dosya('Firma')) from public.provider_incidents where service_id = pg_temp.svc('Firma') $$, '42501', null, 'nedenin kalktığını saha direktörü yazamaz');
select pg_temp.kim(1);
select throws_ok($$ select public.resolve_provider_incident(id, 'Kalktı', null) from public.provider_incidents where service_id = pg_temp.svc('Firma') $$, '23514', 'Nedenin nasıl kalktığını yazın ve belgesini ekleyin', 'belge zorunludur');
select lives_ok($$ select public.resolve_provider_incident(id, 'Kalktı', pg_temp.dosya('Firma')) from public.provider_incidents where service_id = pg_temp.svc('Firma') $$, 'Direktör nedeni kaldırır');
select throws_ok($$ select public.resolve_provider_incident(id, 'Kalktı', pg_temp.dosya('Firma')) from public.provider_incidents where service_id = pg_temp.svc('Firma') $$, '23514', 'Bu nedenin kalktığı zaten kayıtlı', 'iki kez kaldırılmaz');
select is((select listed from public.provider_register where name = 'Firma'), true, 'neden kalkınca hizmet listeye döner');
select pg_temp.kim(5);
select is((select count(*)::int from public.provider_incidents), 0, 'diğer personel kayıtları göremez');

select * from finish();
rollback;
