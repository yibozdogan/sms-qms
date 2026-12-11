begin;
select plan(5);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');

insert into public.profiles (id, full_name, email, created_at) values
  ('11111111-1111-1111-1111-111111111111', 'Admin', 'admin@test.local', '2030-01-01'),
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local', default);
insert into public.user_roles (user_id, role) values
  ('11111111-1111-1111-1111-111111111111', 'admin'),
  ('22222222-2222-2222-2222-222222222222', 'flight_crew');

select ok(
  (select created_at <= now() from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  'istemcinin gönderdiği gelecek tarihli created_at yok sayılır'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);

select is((select count(*)::int from public.profiles), 2, 'giriş yapmış kullanıcı profilleri görebilir');
select is(public.is_manager(), false, 'flight_crew yönetici değildir');
select throws_ok(
  $$ insert into public.user_roles (user_id, role) values ('22222222-2222-2222-2222-222222222222', 'admin') $$,
  '42501', null, 'admin olmayan kullanıcı rol atayamaz'
);

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', true);
select is(public.has_role('admin'), true, 'admin rolü tanınır');

select * from finish();
rollback;
