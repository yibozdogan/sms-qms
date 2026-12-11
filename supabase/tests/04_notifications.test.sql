begin;
select plan(30);
set local timezone = 'Europe/Istanbul';

-- Önceden var olan veriden bağımsızlık: yalnızca bu işlem içinde (rollback) mevcut açık işler
-- iptal edilir ve mevcut kullanıcılar pasifleştirilir; böylece tarama yalnızca fixture'ları görür.
update public.due_items set state = 'cancelled' where state = 'open';
update public.profiles set active = false where active;

insert into auth.users (id, email) values
  ('44444444-4444-4444-4444-444444444444', 'sm@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');
insert into public.profiles (id, full_name, email) values
  ('44444444-4444-4444-4444-444444444444', 'Safety Manager', 'sm@test.local')
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email, active = excluded.active;
insert into public.profiles (id, full_name, email, manager_id) values
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local', '44444444-4444-4444-4444-444444444444')
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email, active = excluded.active, manager_id = excluded.manager_id;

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
  ('88888888-8888-8888-8888-888888888888', 'InactMgr', 'inactmgr@test.local', false)
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email, active = excluded.active;
insert into public.profiles (id, full_name, email, manager_id) values
  ('77777777-7777-7777-7777-777777777777', 'Orphan', 'orphan@test.local', '88888888-8888-8888-8888-888888888888')
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email, active = excluded.active, manager_id = excluded.manager_id;
insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date) values
  ('action', 'pasif sahip', 'x', gen_random_uuid(), '66666666-6666-6666-6666-666666666666', current_date - 1),
  ('action', 'pasif yönetici', 'x', gen_random_uuid(), '77777777-7777-7777-7777-777777777777', current_date - 1);

select is(public.scan_due_items(), 1, 'pasif sahibe bildirim yok, pasif yöneticiye eskalasyon yok; yalnız sahip bildirimi');
select is((select count(*)::int from public.notifications where recipient_id in ('66666666-6666-6666-6666-666666666666','88888888-8888-8888-8888-888888888888')), 0, 'pasif kullanıcılar bildirim almaz');
select is((select count(*)::int from public.notifications where recipient_id = '77777777-7777-7777-7777-777777777777' and reason = 'overdue'), 1, 'pasif yöneticisi olan sahip yine de bildirim alır');
select cmp_ok((select count(*)::int from public.audit_log where table_name = 'notifications'), '>', 0, 'notifications denetim kaydına bağlı');

-- I3: aktif yöneticisi olmayan veya pasif sahipli gecikmiş iş sessiz kalmaz.
insert into auth.users (id, email) values ('99999999-9999-9999-9999-999999999999', 'nomgr@test.local');
update public.profiles set active = true, full_name = 'NoMgr' where id = '99999999-9999-9999-9999-999999999999';
insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date) values
  ('action', 'yöneticisiz', 'x', gen_random_uuid(), '99999999-9999-9999-9999-999999999999', current_date - 1);
insert into public.user_roles (user_id, role) values ('44444444-4444-4444-4444-444444444444', 'safety_manager');

select is(public.scan_due_items(), 4, 'safety_manager varken: pasif sahip, pasif yönetici ve yöneticisiz işler eskale edilir, yöneticisiz sahip bildirim alır');
select is(
  (select array_agg(n.recipient_id::text) from public.notifications n join public.due_items d on d.id = n.due_item_id
    where d.title = 'pasif sahip' and n.reason = 'escalation'),
  array['44444444-4444-4444-4444-444444444444'], 'pasif sahibin gecikmiş işi safety_manager''a eskale edilir'
);
select is(
  (select array_agg(n.recipient_id::text) from public.notifications n join public.due_items d on d.id = n.due_item_id
    where d.title = 'pasif yönetici' and n.reason = 'escalation'),
  array['44444444-4444-4444-4444-444444444444'], 'yöneticisi pasif olan sahibin gecikmiş işi safety_manager''a eskale edilir'
);
select is(
  (select array_agg(n.recipient_id::text) from public.notifications n join public.due_items d on d.id = n.due_item_id
    where d.title = 'yöneticisiz' and n.reason = 'escalation'),
  array['44444444-4444-4444-4444-444444444444'], 'yöneticisi olmayan sahibin gecikmiş işi safety_manager''a eskale edilir'
);
select is(
  (select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
    where d.title = 'pasif sahip' and n.reason <> 'escalation'),
  0, 'pasif sahibe sahip hatırlatması gitmez'
);

delete from public.user_roles where user_id = '44444444-4444-4444-4444-444444444444' and role = 'safety_manager';
insert into auth.users (id, email) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'am@test.local');
update public.profiles set active = true, full_name = 'AM' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
insert into public.user_roles (user_id, role) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'accountable_manager');
do $$ begin perform public.scan_due_items(); end $$;
select is(
  (select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
    where d.title = 'yöneticisiz' and n.reason = 'escalation' and n.recipient_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  1, 'aktif safety_manager yoksa eskalasyon accountable_manager''a gider'
);
select is(
  (select count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
    where d.title = 'gecikmiş' and n.reason = 'escalation' and n.recipient_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  0, 'aktif yöneticisi olan sahibin işi yalnızca yöneticisine eskale edilir'
);

-- I2: başarısız teslim denemeleri
select has_column('public', 'notifications', 'attempts', 'notifications.attempts kolonu var');
select col_default_is('public', 'notifications', 'attempts', '0', 'attempts varsayılanı 0');
select has_column('public', 'notifications', 'last_error', 'notifications.last_error kolonu var');
select has_column('public', 'notifications', 'failed_at', 'notifications.failed_at kolonu var');

set local role service_role;
select lives_ok(
  $$ select public.mark_notification_failed(
       (select min(n.id) from public.notifications n join public.due_items d on d.id = n.due_item_id where d.title = 'bugün'),
       repeat('x', 800)) $$,
  'service_role bildirimi başarısız olarak işaretleyebilir'
);
reset role;
select is(
  (select attempts || ':' || length(last_error) || ':' || (failed_at is not null)
     from public.notifications n join public.due_items d on d.id = n.due_item_id where d.title = 'bugün'),
  '1:500:true', 'başarısız işaretleme denemeyi artırır, hatayı 500 karakterle sınırlar, failed_at doldurur'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","aal":"aal2"}', true);
select throws_ok($$ select public.mark_notification_failed(1, 'x') $$, '42501', null, 'kullanıcı bildirimi başarısız işaretleyemez');
reset role;
select is(has_function_privilege('anon', 'public.mark_notification_failed(bigint, text)', 'execute'), false, 'anon mark_notification_failed çalıştıramaz');

set local role service_role;
select lives_ok($$ select public.mark_notifications_sent(array(select id from public.notifications)) $$, 'service_role tüm bildirimleri gönderildi olarak işaretleyebilir');
reset role;
select is((select count(*)::int from public.notifications where sent_at is null), 0, 'gönderim işaretlendikten sonra bekleyen (sent_at boş) bildirim kalmaz');

set local role service_role;
do $$ begin
  perform public.mark_notification_failed(
    (select min(n.id) from public.notifications n join public.due_items d on d.id = n.due_item_id where d.title = '7 gün'), 'geç hata');
end $$;
reset role;
select is(
  (select attempts from public.notifications n join public.due_items d on d.id = n.due_item_id where d.title = '7 gün'),
  0, 'gönderilmiş bildirim başarısız olarak işaretlenmez'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","aal":"aal2"}', true);
select throws_ok($$ select public.mark_notifications_sent(array[1::bigint]) $$, '42501', null, 'kullanıcı bildirimi gönderildi işaretleyemez');

select * from finish();
rollback;
