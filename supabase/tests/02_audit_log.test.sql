begin;
select plan(14);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');
-- auth.users tetikleyicisi pasif profil açar; fixture değerleri upsert ile uygulanır.
insert into public.profiles (id, full_name, email) values
  ('11111111-1111-1111-1111-111111111111', 'Admin', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local')
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email, active = true;
insert into public.user_roles (user_id, role) values
  ('11111111-1111-1111-1111-111111111111', 'admin'),
  ('22222222-2222-2222-2222-222222222222', 'flight_crew');

select is(
  (select count(*)::int from public.audit_log
    where table_name = 'profiles' and action = 'INSERT'
      and record_id = '22222222-2222-2222-2222-222222222222'),
  1, 'profil eklemesi audit log''a yazılır'
);

update public.profiles set full_name = 'Pilot Bir' where id = '22222222-2222-2222-2222-222222222222';

select is(
  (select old_data->>'full_name' || '>' || (new_data->>'full_name') from public.audit_log
    where table_name = 'profiles' and action = 'UPDATE' order by id desc limit 1),
  'Pilot>Pilot Bir', 'güncelleme önceki ve sonraki değeri saklar'
);

select throws_ok($$ update public.audit_log set action = 'DELETE' $$, 'P0001', 'audit_log is append-only', 'audit log güncellenemez');
select throws_ok($$ delete from public.audit_log $$, 'P0001', 'audit_log is append-only', 'audit log silinemez');

select throws_ok($$ truncate public.audit_log $$, 'P0001', 'audit_log is append-only', 'audit log truncate edilemez');
select throws_ok($$ insert into public.audit_log (table_name, record_id, action) values ('x', 'y', 'INSERT') $$,
  'P0001', 'audit_log is append-only', 'audit log''a doğrudan insert yapılamaz');

set local session_replication_role = replica;
select throws_ok($$ update public.audit_log set action = 'DELETE' $$, 'P0001', 'audit_log is append-only', 'replica modunda da audit log güncellenemez');
reset session_replication_role;

select is(
  (select record_id from public.audit_log where table_name = 'user_roles' and action = 'INSERT'
     and new_data->>'role' = 'flight_crew' limit 1),
  '22222222-2222-2222-2222-222222222222:flight_crew', 'user_roles record_id user_id:role biçimindedir'
);

set local role service_role;
select throws_ok($$ insert into public.audit_log (table_name, record_id, action) values ('x', 'y', 'INSERT') $$,
  '42501', null, 'service_role audit log''a insert yapamaz');
select throws_ok($$ update public.audit_log set action = 'DELETE' $$,
  '42501', null, 'service_role audit log''u güncelleyemez');
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","aal":"aal2"}', true);
select is((select count(*)::int from public.audit_log), 0, 'yetkisiz kullanıcı audit log göremez');

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","aal":"aal2"}', true);
select ok((select count(*) from public.audit_log) > 0, 'admin audit log görebilir');

select throws_ok($$ select public.enable_audit('public.profiles') $$, '42501', null, 'authenticated enable_audit çağıramaz');
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","aal":"aal2"}', true);
update public.profiles set full_name = 'Pilot Iki' where id = '22222222-2222-2222-2222-222222222222';
reset role;
select is(
  (select actor_id from public.audit_log where table_name = 'profiles' and action = 'UPDATE'
     and new_data->>'full_name' = 'Pilot Iki'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'audit actor_id admin uuid''sidir'
);

select * from finish();
rollback;
