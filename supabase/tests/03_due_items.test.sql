begin;
select plan(17);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'staff@test.local'),
  ('55555555-5555-5555-5555-555555555555', 'mgr@test.local');
insert into public.profiles (id, full_name, email) values
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'Staff', 'staff@test.local'),
  ('55555555-5555-5555-5555-555555555555', 'Manager', 'mgr@test.local')
on conflict (id) do update set full_name = excluded.full_name, email = excluded.email, active = true;
insert into public.user_roles (user_id, role) values ('55555555-5555-5555-5555-555555555555', 'safety_manager');

insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date, state) values
  ('action', 'gecikmiş',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 1, 'open'),
  ('action', 'bugün',      'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date,     'open'),
  ('action', 'yakında',    'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 7, 'open'),
  ('action', 'zamanında',  'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 8, 'open'),
  ('action', 'kapalı',     'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 9, 'done');

select results_eq(
  $$ select title || ':' || status from public.due_items_status
     where owner_id = '22222222-2222-2222-2222-222222222222' order by due_date, title $$,
  $$ values ('kapalı:closed'), ('gecikmiş:overdue'), ('bugün:due_today'), ('yakında:due_soon'), ('zamanında:on_track') $$,
  'durumlar vade tarihine göre doğru hesaplanır'
);

-- "Bugün" oturum saat diliminden bağımsız olarak Europe/Istanbul takvim günüdür. UTC+14 ve UTC-12
-- birlikte sınanır: günün her saatinde en az biri İstanbul'dan farklı bir tarihe düşer.
set local timezone = 'Pacific/Kiritimati';
select results_eq(
  $$ select title || ':' || status from public.due_items_status
     where owner_id = '22222222-2222-2222-2222-222222222222' order by due_date, title $$,
  $$ values ('kapalı:closed'), ('gecikmiş:overdue'), ('bugün:due_today'), ('yakında:due_soon'), ('zamanında:on_track') $$,
  'UTC+14 oturumunda durumlar İstanbul gününe göre hesaplanır'
);
set local timezone = 'Etc/GMT+12';
select results_eq(
  $$ select title || ':' || status from public.due_items_status
     where owner_id = '22222222-2222-2222-2222-222222222222' order by due_date, title $$,
  $$ values ('kapalı:closed'), ('gecikmiş:overdue'), ('bugün:due_today'), ('yakında:due_soon'), ('zamanında:on_track') $$,
  'UTC-12 oturumunda durumlar İstanbul gününe göre hesaplanır'
);
set local timezone = 'Europe/Istanbul';

update public.due_items set state = 'done' where title = 'bugün' and owner_id = '22222222-2222-2222-2222-222222222222';
select ok((select completed_at is not null from public.due_items where title = 'bugün' and owner_id = '22222222-2222-2222-2222-222222222222'), 'done olunca completed_at sunucuda dolar');
update public.due_items set state = 'done' where title = 'bugün' and owner_id = '22222222-2222-2222-2222-222222222222';
update public.due_items set state = 'open' where title = 'bugün' and owner_id = '22222222-2222-2222-2222-222222222222';
select is((select completed_at from public.due_items where title = 'bugün' and owner_id = '22222222-2222-2222-2222-222222222222'), null, 'open durumuna dönünce completed_at temizlenir');
select ok(
  exists (select 1 from public.audit_log where table_name = 'due_items' and action = 'UPDATE'
    and record_id in (select id::text from public.due_items where owner_id = '22222222-2222-2222-2222-222222222222')),
  'vadeli iş güncellemesi audit log''a yazılır'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","aal":"aal2"}', true);

select is(
  (select sum(n)::int from public.my_due_counts()),
  (select count(*)::int from public.due_items_status where state = 'open'),
  'sayaç toplamı açık kayıt sayısıyla birebir aynıdır'
);
select is((select n::int from public.my_due_counts() where status = 'overdue'), 1, 'gecikmiş sayısı 1');
select throws_ok($$ delete from public.due_items $$, '42501', null, 'vadeli iş silinemez');

select throws_ok($$ update public.due_items set due_date = current_date + 30 where title = 'gecikmiş' $$, '42501', null, 'sorumlu vade tarihini değiştiremez');
select throws_ok($$ update public.due_items set state = 'cancelled' where title = 'gecikmiş' $$, '42501', null, 'sorumlu işi iptal edemez');
select throws_ok($$ update public.due_items set owner_id = '33333333-3333-3333-3333-333333333333' where title = 'gecikmiş' $$, '42501', null, 'sorumlu işi başkasına devredemez');
select lives_ok($$ update public.due_items set state = 'done' where title = 'zamanında' $$, 'sorumlu işi tamamlandı olarak işaretleyebilir');

select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333","aal":"aal2"}', true);
select is((select count(*)::int from public.due_items), 0, 'başkasının vadeli işini göremez');
select throws_ok(
  $$ insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
     values ('action', 'x', 'x', gen_random_uuid(), '33333333-3333-3333-3333-333333333333', current_date) $$,
  '42501', null, 'yönetici olmayan vadeli iş oluşturamaz'
);

select set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","aal":"aal2"}', true);
select is(
  (select count(*)::int from public.due_items where owner_id in (
    '22222222-2222-2222-2222-222222222222', '33333333-3333-3333-3333-333333333333', '55555555-5555-5555-5555-555555555555')),
  5, 'yönetici tüm vadeli işleri görür'
);
select lives_ok($$ update public.due_items set due_date = current_date + 30 where title = 'gecikmiş' and owner_id = '22222222-2222-2222-2222-222222222222' $$, 'yönetici vade tarihini değiştirebilir');

select * from finish();
rollback;
