begin;
select plan(6);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');
insert into public.profiles (id, full_name, email) values
  ('11111111-1111-1111-1111-111111111111', 'Admin', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local');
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

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);
select is((select count(*)::int from public.audit_log), 0, 'yetkisiz kullanıcı audit log göremez');

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', true);
select ok((select count(*) from public.audit_log) > 0, 'admin audit log görebilir');

select * from finish();
rollback;
