begin;
select plan(13);

-- Kullanıcı açma: auth.users eklemesi PASİF profil üretir.
insert into auth.users (id, email, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local', '{}'::jsonb),
  ('22222222-2222-2222-2222-222222222222', 'ayse.yilmaz@test.local', '{"full_name":"Ayşe Yılmaz"}'::jsonb);

select is(
  (select full_name || '|' || email || '|' || active from public.profiles where id = '22222222-2222-2222-2222-222222222222'),
  'Ayşe Yılmaz|ayse.yilmaz@test.local|false', 'yeni auth kullanıcısı için metadata adıyla pasif profil oluşur'
);
select is(
  (select full_name || '|' || active from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  'admin|false', 'ad yoksa e-postanın yerel kısmı kullanılır'
);
select is(
  (select db_role from public.audit_log where table_name = 'profiles' and action = 'INSERT'
     and record_id = '22222222-2222-2222-2222-222222222222'),
  'postgres', 'profil açma audit kaydı veritabanı rolünü taşır'
);

update public.profiles set active = true where id in ('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222');
insert into public.user_roles (user_id, role) values ('11111111-1111-1111-1111-111111111111', 'admin');

-- Audit kaydı: kimlik bilgisi auth.uid() boş olduğunda da kalır.
update public.profiles set full_name = 'SQL Editor' where id = '22222222-2222-2222-2222-222222222222';
select is(
  (select coalesce(actor_id::text, '-') || '|' || db_role || '|' || coalesce(jwt_role, '-') || '|' || coalesce(aal, '-')
     from public.audit_log where table_name = 'profiles' and new_data->>'full_name' = 'SQL Editor'),
  '-|postgres|-|-', 'SQL Editor değişikliği db_role=postgres ile kaydedilir'
);

set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
update public.profiles set full_name = 'Servis' where id = '22222222-2222-2222-2222-222222222222';
reset role;
select is(
  (select coalesce(actor_id::text, '-') || '|' || db_role || '|' || coalesce(jwt_role, '-')
     from public.audit_log where table_name = 'profiles' and new_data->>'full_name' = 'Servis'),
  '-|service_role|service_role', 'service_role değişikliği db_role ve jwt_role ile kaydedilir'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated","aal":"aal2"}', true);
update public.profiles set full_name = 'Admin Eliyle' where id = '22222222-2222-2222-2222-222222222222';
reset role;
select is(
  (select actor_id::text || '|' || db_role || '|' || jwt_role || '|' || aal
     from public.audit_log where table_name = 'profiles' and new_data->>'full_name' = 'Admin Eliyle'),
  '11111111-1111-1111-1111-111111111111|authenticated|authenticated|aal2', 'kullanıcı değişikliği actor, db_role, jwt_role ve aal ile kaydedilir'
);
select set_config('request.jwt.claims', '', true);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated","aal":"aal2"}', true);
select throws_ok(
  $$ insert into public.audit_log (table_name, record_id, action, db_role) values ('x', 'y', 'INSERT', 'postgres') $$,
  '42501', null, 'kullanıcı sahte db_role ile audit kaydı ekleyemez'
);
reset role;
select set_config('request.jwt.claims', '', true);

select throws_ok($$ update public.audit_log set db_role = 'x' $$, 'P0001', 'audit_log is append-only', 'yeni kolonlar da değiştirilemez');

-- Replica modu (geri yükleme/mantıksal çoğaltma): ALWAYS tetikleyiciler yine çalışır.
set local session_replication_role = replica;
update public.profiles set full_name = 'Replica' where id = '22222222-2222-2222-2222-222222222222';
select is(
  (select count(*)::int from public.audit_log where table_name = 'profiles' and new_data->>'full_name' = 'Replica'),
  1, 'replica modunda denetlenen tablo güncellemesi yine audit kaydı üretir'
);
select throws_ok(
  $$ insert into public.audit_log (table_name, record_id, action) values ('x', 'y', 'INSERT') $$,
  'P0001', 'audit_log is append-only', 'replica modunda audit_log''a doğrudan insert yine reddedilir'
);
select throws_ok($$ delete from public.audit_log $$, 'P0001', 'audit_log is append-only', 'replica modunda audit log silinemez');
reset session_replication_role;

select has_trigger('auth', 'users', 'on_auth_user_created', 'auth.users üzerinde profil açma tetikleyicisi var');
select is(has_function_privilege('authenticated', 'public.handle_new_user()', 'EXECUTE'), false, 'authenticated handle_new_user çalıştıramaz');

select * from finish();
rollback;
