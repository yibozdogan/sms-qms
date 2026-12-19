begin;
select plan(4);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a1800000-0000-0000-0000-000000000001', 'cm@saha.test'),
  ('a1800000-0000-0000-0000-000000000002', 'denetci@saha.test'),
  ('a1800000-0000-0000-0000-000000000003', 'sorumlu@saha.test'),
  ('a1800000-0000-0000-0000-000000000004', 'yeni@saha.test');
update public.profiles set active = true where id::text like 'a1800000-%';
insert into public.user_roles (user_id, role) values
  ('a1800000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a1800000-0000-0000-0000-000000000002', 'staff'),
  ('a1800000-0000-0000-0000-000000000003', 'post_holder'),
  ('a1800000-0000-0000-0000-000000000004', 'post_holder');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1800000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);

insert into public.audit_areas (id, code, name, manager_id) values
  ('f1800000-0000-0000-0000-000000000001', 'SAHA18', 'Test sahası', 'a1800000-0000-0000-0000-000000000003');
insert into public.auditor_authorizations (auditor_id, area_id) values
  ('a1800000-0000-0000-0000-000000000002', 'f1800000-0000-0000-0000-000000000001');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('a1900000-0000-0000-0000-000000000001', 'f1800000-0000-0000-0000-000000000001', 'plansiz', 'Test', public.istanbul_today() + 10, 'a1800000-0000-0000-0000-000000000002');

select lives_ok($$ update public.audit_areas set manager_id = 'a1800000-0000-0000-0000-000000000004' where id = 'f1800000-0000-0000-0000-000000000001' $$,
  'uyum yöneticisi idari sorumluyu değiştirir');
select is((select manager_id from public.audit_areas where id = 'f1800000-0000-0000-0000-000000000001'),
  'a1800000-0000-0000-0000-000000000004'::uuid, 'yeni idari sorumlu kaydedilir');
select throws_ok($$ update public.audit_areas set manager_id = 'a1800000-0000-0000-0000-000000000002' where id = 'f1800000-0000-0000-0000-000000000001' $$,
  '23514', 'Bu kişi sahada açık bir denetimin baş denetçisi; idari sorumlu yapılamaz (SHT-UYUMLULUK İZLEME 9(7))',
  'açık denetimin baş denetçisi idari sorumlu yapılamaz');

select set_config('request.jwt.claims', '{"sub":"a1800000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
update public.audit_areas set manager_id = 'a1800000-0000-0000-0000-000000000002' where id = 'f1800000-0000-0000-0000-000000000001';
reset role;
select is((select manager_id from public.audit_areas where id = 'f1800000-0000-0000-0000-000000000001'),
  'a1800000-0000-0000-0000-000000000004'::uuid, 'uyum yöneticisi olmayan idari sorumluyu değiştiremez');

select * from finish();
rollback;
