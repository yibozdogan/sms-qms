begin;
select plan(15);

insert into auth.users (id, email) values
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'staff@test.local'),
  ('55555555-5555-5555-5555-555555555555', 'mgr@test.local');
insert into public.profiles (id, full_name, email) values
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'Staff', 'staff@test.local'),
  ('55555555-5555-5555-5555-555555555555', 'Manager', 'mgr@test.local');
insert into public.user_roles (user_id, role) values ('55555555-5555-5555-5555-555555555555', 'safety_manager');

insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date, state) values
  ('action', 'gecikmiş',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 1, 'open'),
  ('action', 'bugün',      'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date,     'open'),
  ('action', 'yakında',    'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 7, 'open'),
  ('action', 'zamanında',  'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 8, 'open'),
  ('action', 'kapalı',     'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 9, 'done');

select results_eq(
  $$ select title || ':' || status from public.due_items_status order by due_date, title $$,
  $$ values ('kapalı:closed'), ('gecikmiş:overdue'), ('bugün:due_today'), ('yakında:due_soon'), ('zamanında:on_track') $$,
  'durumlar vade tarihine göre doğru hesaplanır'
);

update public.due_items set state = 'done' where title = 'bugün';
select ok((select completed_at is not null from public.due_items where title = 'bugün'), 'done olunca completed_at sunucuda dolar');
update public.due_items set state = 'done' where title = 'bugün';
update public.due_items set state = 'open' where title = 'bugün';
select is((select completed_at from public.due_items where title = 'bugün'), null, 'open durumuna dönünce completed_at temizlenir');
select ok(
  exists (select 1 from public.audit_log where table_name = 'due_items' and action = 'UPDATE'),
  'vadeli iş güncellemesi audit log''a yazılır'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);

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

select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333"}', true);
select is((select count(*)::int from public.due_items), 0, 'başkasının vadeli işini göremez');
select throws_ok(
  $$ insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
     values ('action', 'x', 'x', gen_random_uuid(), '33333333-3333-3333-3333-333333333333', current_date) $$,
  '42501', null, 'yönetici olmayan vadeli iş oluşturamaz'
);

select set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555"}', true);
select is((select count(*)::int from public.due_items), 5, 'yönetici tüm vadeli işleri görür');
select lives_ok($$ update public.due_items set due_date = current_date + 30 where title = 'gecikmiş' $$, 'yönetici vade tarihini değiştirebilir');

select * from finish();
rollback;
