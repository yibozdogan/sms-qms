begin;
select plan(14);

insert into auth.users (id, email) values
  ('44444444-4444-4444-4444-444444444444', 'sm@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');
insert into public.profiles (id, full_name, email) values
  ('44444444-4444-4444-4444-444444444444', 'Safety Manager', 'sm@test.local');
insert into public.profiles (id, full_name, email, manager_id) values
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local', '44444444-4444-4444-4444-444444444444');

insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date) values
  ('action', '7 gün',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 7),
  ('action', 'bugün',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date),
  ('action', 'gecikmiş','x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 2),
  ('action', '3 gün',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 3);
insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date, state) values
  ('action', 'tamamlandı', 'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 1, 'done');

-- Tarama fonksiyonu kendi saat dilimini (Europe/Istanbul) ayarlar; oturum UTC olsa da sonuç değişmemeli.
set local timezone = 'UTC';

select is(public.scan_due_items(), 4, 'ilk tarama 4 bildirim üretir (7 gün, bugün, gecikmiş, eskalasyon)');
select is(public.scan_due_items(), 0, 'aynı gün ikinci tarama tekrar bildirim üretmez');
select is(
  (select recipient_id::text from public.notifications where reason = 'escalation'),
  '44444444-4444-4444-4444-444444444444', 'eskalasyon yöneticiye gider'
);
select is((select count(*)::int from public.notifications where reason = 'due_in_7'), 1, '3 gün kalan iş için ara bildirim yok, 7 gün için var');
select is((select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id where d.title = 'tamamlandı'), 0, 'tamamlanmış iş için bildirim üretilmez');
select is(current_setting('TimeZone'), 'UTC', 'tarama testi UTC oturum saat diliminde çalışır');
select is((select count(*)::int from cron.job where jobname = 'scan-due-items'), 1, 'günlük cron işi tanımlı');

insert into auth.users (id, email) values
  ('66666666-6666-6666-6666-666666666666', 'inactive@test.local'),
  ('77777777-7777-7777-7777-777777777777', 'orphan@test.local'),
  ('88888888-8888-8888-8888-888888888888', 'inactmgr@test.local');
insert into public.profiles (id, full_name, email, active) values
  ('66666666-6666-6666-6666-666666666666', 'Inactive', 'inactive@test.local', false),
  ('88888888-8888-8888-8888-888888888888', 'InactMgr', 'inactmgr@test.local', false);
insert into public.profiles (id, full_name, email, manager_id) values
  ('77777777-7777-7777-7777-777777777777', 'Orphan', 'orphan@test.local', '88888888-8888-8888-8888-888888888888');
insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date) values
  ('action', 'pasif sahip', 'x', gen_random_uuid(), '66666666-6666-6666-6666-666666666666', current_date - 1),
  ('action', 'pasif yönetici', 'x', gen_random_uuid(), '77777777-7777-7777-7777-777777777777', current_date - 1);

select is(public.scan_due_items(), 1, 'pasif sahibe bildirim yok, pasif yöneticiye eskalasyon yok; yalnız sahip bildirimi');
select is((select count(*)::int from public.notifications where recipient_id in ('66666666-6666-6666-6666-666666666666','88888888-8888-8888-8888-888888888888')), 0, 'pasif kullanıcılar bildirim almaz');
select is((select count(*)::int from public.notifications where recipient_id = '77777777-7777-7777-7777-777777777777' and reason = 'overdue'), 1, 'pasif yöneticisi olan sahip yine de bildirim alır');
select cmp_ok((select count(*)::int from public.audit_log where table_name = 'notifications'), '>', 0, 'notifications denetim kaydına bağlı');

set local role service_role;
select lives_ok($$ select public.mark_notifications_sent(array(select id from public.notifications)) $$, 'service_role tüm bildirimleri gönderildi olarak işaretleyebilir');
reset role;
select is((select count(*)::int from public.notifications where sent_at is null), 0, 'gönderim işaretlendikten sonra bekleyen (sent_at boş) bildirim kalmaz');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);
select throws_ok($$ select public.mark_notifications_sent(array[1::bigint]) $$, '42501', null, 'kullanıcı bildirimi gönderildi işaretleyemez');

select * from finish();
rollback;
