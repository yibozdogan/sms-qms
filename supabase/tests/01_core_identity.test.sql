begin;
select plan(16);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'other@test.local'),
  ('44444444-4444-4444-4444-444444444444', 'inactive-admin@test.local');

-- auth.users eklemesi handle_new_user ile pasif profil açar; INSERT yolunu (created_at yok sayılır)
-- doğrudan sınamak için otomatik profiller bu işlem içinde silinip yeniden eklenir.
delete from public.profiles where id in (
  '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
  '33333333-3333-3333-3333-333333333333', '44444444-4444-4444-4444-444444444444');

insert into public.profiles (id, full_name, email, created_at) values
  ('11111111-1111-1111-1111-111111111111', 'Admin', 'admin@test.local', '2030-01-01'),
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local', default),
  ('33333333-3333-3333-3333-333333333333', 'Other', 'other@test.local', default);
insert into public.profiles (id, full_name, email, active) values
  ('44444444-4444-4444-4444-444444444444', 'Inactive Admin', 'inactive-admin@test.local', false);
insert into public.user_roles (user_id, role) values
  ('11111111-1111-1111-1111-111111111111', 'admin'),
  ('22222222-2222-2222-2222-222222222222', 'flight_crew'),
  ('44444444-4444-4444-4444-444444444444', 'admin'),
  ('44444444-4444-4444-4444-444444444444', 'safety_manager');

select ok(
  (select created_at <= now() from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  'istemcinin gönderdiği gelecek tarihli created_at yok sayılır'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","aal":"aal2"}', true);

select is(
  (select count(*)::int from public.profiles where id in (
    '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
    '33333333-3333-3333-3333-333333333333', '44444444-4444-4444-4444-444444444444')),
  4, 'giriş yapmış aktif kullanıcı profilleri görebilir'
);
select is(public.is_manager(), false, 'flight_crew yönetici değildir');
select throws_ok(
  $$ insert into public.user_roles (user_id, role) values ('22222222-2222-2222-2222-222222222222', 'admin') $$,
  '42501', null, 'admin olmayan kullanıcı rol atayamaz'
);

update public.profiles set manager_id = '33333333-3333-3333-3333-333333333333'
  where id = '22222222-2222-2222-2222-222222222222';
select is(
  (select manager_id from public.profiles where id = '22222222-2222-2222-2222-222222222222'),
  null::uuid, 'admin olmayan kullanıcı kendi manager_id değerini değiştiremez'
);

delete from public.user_roles where user_id = '22222222-2222-2222-2222-222222222222';
update public.user_roles set role = 'staff' where user_id = '22222222-2222-2222-2222-222222222222';
select is(
  (select array_agg(role::text) from public.user_roles where user_id = '22222222-2222-2222-2222-222222222222'),
  array['flight_crew'], 'admin olmayan kullanıcı kendi rol satırını silemez veya değiştiremez'
);

select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-4444-444444444444","aal":"aal2"}', true);
select is(public.has_role('admin'), false, 'pasif admin için has_role(admin) false döner');
select is(public.is_manager(), false, 'pasif safety_manager için is_manager() false döner');
select is(
  (select array_agg(id::text) from public.profiles),
  array['44444444-4444-4444-4444-444444444444'], 'pasif kullanıcı yalnızca kendi profilini görür'
);
select is((select count(*)::int from public.user_roles), 0, 'pasif kullanıcı rol atamalarını göremez');

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","aal":"aal2"}', true);
select is(public.has_role('admin'), true, 'admin rolü tanınır');
select lives_ok(
  $$ insert into public.user_roles (user_id, role) values ('33333333-3333-3333-3333-333333333333', 'staff') $$,
  'admin başka kullanıcıya rol atayabilir'
);
select throws_ok(
  $$ delete from public.profiles where id = '33333333-3333-3333-3333-333333333333' $$,
  '42501', null, 'admin dahil hiçbir kullanıcı profil silemez (pasifleştirilir)'
);
update public.profiles set active = false where id = '33333333-3333-3333-3333-333333333333';
select is(
  (select active from public.profiles where id = '33333333-3333-3333-3333-333333333333'),
  false, 'admin kullanıcıyı pasifleştirebilir'
);
select is(
  (select count(*)::int from public.user_roles where user_id in (
    '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222',
    '33333333-3333-3333-3333-333333333333', '44444444-4444-4444-4444-444444444444')),
  5, 'aktif admin tüm rol atamalarını görür'
);

reset role;
update public.profiles set created_at = '2000-01-01', updated_at = '2000-01-01', full_name = 'Pilot 2'
  where id = '22222222-2222-2222-2222-222222222222';
select ok(
  (select created_at = now() and updated_at = now() from public.profiles
    where id = '22222222-2222-2222-2222-222222222222'),
  'UPDATE created_at değerini korur, updated_at sunucu tarafından atanır'
);

select * from finish();
rollback;
