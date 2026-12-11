begin;
select plan(19);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'other@test.local');
update public.profiles set active = true where id in (
  '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '33333333-3333-3333-3333-333333333333');
insert into public.user_roles (user_id, role) values
  ('11111111-1111-1111-1111-111111111111', 'admin'),
  ('22222222-2222-2222-2222-222222222222', 'flight_crew');

insert into public.due_items (id, kind, title, source_table, source_id, owner_id, due_date) values
  ('d0000000-0000-0000-0000-000000000001', 'action', 'pilot işi', 'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date),
  ('d0000000-0000-0000-0000-000000000002', 'action', 'diğer işi', 'x', gen_random_uuid(), '33333333-3333-3333-3333-333333333333', current_date);
insert into public.notifications (due_item_id, recipient_id, reason, for_date) values
  ('d0000000-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'due_today', current_date),
  ('d0000000-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'due_today', current_date);

set local role authenticated;

-- aal1: şifreyle giriş yapmış ama TOTP doğrulamamış oturum hiçbir tabloyu göremez/yazamaz.
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated","aal":"aal1"}', true);
select is(public.is_aal2(), false, 'aal1 oturumu için is_aal2() false');
select is((select count(*)::int from public.profiles), 0, 'aal1 oturumu profilleri göremez');
select is((select count(*)::int from public.user_roles), 0, 'aal1 oturumu rolleri göremez');
select is((select count(*)::int from public.due_items), 0, 'aal1 oturumu kendi vadeli işini göremez');
select is((select count(*)::int from public.due_items_status), 0, 'aal1 oturumu durum görünümünde satır göremez');
select is((select count(*)::int from public.my_due_counts()), 0, 'aal1 oturumunda sayaçlar boş döner');
select is((select count(*)::int from public.notifications), 0, 'aal1 oturumu bildirimlerini göremez');
update public.due_items set state = 'done' where id = 'd0000000-0000-0000-0000-000000000001';

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated","aal":"aal1"}', true);
select is(public.has_role('admin'), false, 'aal1 admin için has_role(admin) false');
select is(public.is_manager(), false, 'aal1 admin için is_manager() false');
select is((select count(*)::int from public.audit_log), 0, 'aal1 admin audit log göremez');
select throws_ok(
  $$ insert into public.user_roles (user_id, role) values ('33333333-3333-3333-3333-333333333333', 'staff') $$,
  '42501', null, 'aal1 admin rol atayamaz'
);

select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
select is((select count(*)::int from public.due_items), 0, 'aal talebi olmayan token satır göremez');

reset role;
select is(
  (select state::text from public.due_items where id = 'd0000000-0000-0000-0000-000000000001'),
  'open', 'aal1 oturumu kendi vadeli işini tamamlandı yapamaz'
);

-- aal2 kontrol grubu ve bildirim RLS'i
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated","aal":"aal2"}', true);
select is(public.is_aal2(), true, 'aal2 oturumu için is_aal2() true');
select is(
  (select array_agg(title) from public.due_items),
  array['pilot işi'], 'aal2 oturumu yalnızca kendi vadeli işini görür'
);
select is(
  (select array_agg(recipient_id::text) from public.notifications),
  array['22222222-2222-2222-2222-222222222222'], 'kullanıcı yalnızca kendi bildirimini görür, başkasınınkini göremez'
);
select throws_ok(
  $$ update public.notifications set sent_at = now() $$,
  '42501', null, 'kullanıcı bildirimi güncelleyemez'
);

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated","aal":"aal2"}', true);
select is(public.has_role('admin'), true, 'aal2 admin için has_role(admin) true');
select ok((select count(*) from public.audit_log) > 0, 'aal2 admin audit log görür');
reset role;

select * from finish();
rollback;
