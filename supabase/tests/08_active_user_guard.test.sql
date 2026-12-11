begin;
select plan(8);

insert into auth.users (id, email) values
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'gone@test.local');
update public.profiles set active = true where id = '22222222-2222-2222-2222-222222222222';
-- 3333...: pasif kalır (handle_new_user pasif açar)

insert into public.due_items (id, kind, title, source_table, source_id, owner_id, due_date) values
  ('d0000000-0000-0000-0000-000000000001', 'action', 'aktif işi', 'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date),
  ('d0000000-0000-0000-0000-000000000002', 'action', 'pasif işi', 'x', gen_random_uuid(), '33333333-3333-3333-3333-333333333333', current_date);
insert into public.notifications (due_item_id, recipient_id, reason, for_date) values
  ('d0000000-0000-0000-0000-000000000001', '22222222-2222-2222-2222-222222222222', 'due_today', current_date),
  ('d0000000-0000-0000-0000-000000000002', '33333333-3333-3333-3333-333333333333', 'due_today', current_date);

set local role authenticated;

select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.due_items where owner_id = '33333333-3333-3333-3333-333333333333'), 0, 'pasif kullanıcı kendi vadeli işlerini göremez');
select is((select count(*)::int from public.notifications), 0, 'pasif kullanıcı bildirimlerini göremez');
update public.due_items set state = 'done' where id = 'd0000000-0000-0000-0000-000000000002';

select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.due_items where owner_id = '22222222-2222-2222-2222-222222222222'), 1, 'aktif kullanıcı kendi vadeli işini görür');
select is((select count(*)::int from public.notifications), 1, 'aktif kullanıcı bildirimini görür');
with u as (update public.due_items set state = 'done' where id = 'd0000000-0000-0000-0000-000000000001' returning 1)
select is((select count(*)::int from u), 1, 'aktif kullanıcı kendi işini tamamlayabilir');

reset role;
select is((select state::text from public.due_items where id = 'd0000000-0000-0000-0000-000000000002'), 'open', 'pasif kullanıcının işi tamamlanmadı');

-- handle_new_user: e-postasız auth kullanıcısı hata vermez ve profil açılmaz.
select lives_ok($$ insert into auth.users (id) values ('44444444-4444-4444-4444-444444444444') $$, 'e-postasız auth kullanıcısı eklenebilir');
select is((select count(*)::int from public.profiles where id = '44444444-4444-4444-4444-444444444444'), 0, 'e-postasız kullanıcı için profil açılmaz');

select * from finish();
rollback;
