begin;
select plan(7);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c1000000-0000-0000-0000-000000000001', 'cm@num.test'), ('c1000000-0000-0000-0000-000000000002', 'am@num.test'), ('c1000000-0000-0000-0000-000000000003', 'sahip@num.test'), ('c1000000-0000-0000-0000-000000000004', 'denetci@num.test');
update public.profiles set active = true where id::text like 'c1000000-%';
insert into public.user_roles (user_id, role) values
  ('c1000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c1000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c1000000-0000-0000-0000-000000000003', 'post_holder'), ('c1000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c1000000-0000-0000-0000-000000000009', 'T-NUM', 'Test sahası', 'c1000000-0000-0000-0000-000000000003');
insert into public.auditor_authorizations (auditor_id, area_id) values ('c1000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-000000000009');
-- Önceki dönemin numaraları (tetikleyici kapalıyken yazılır).
alter table public.findings disable trigger findings_before_insert;
alter table public.audits disable trigger audits_guard;
insert into public.findings (number, source, area_id, level, title, description, owner_id, original_due_date, due_date) values
  ('BLG-' || to_char(public.istanbul_today(), 'YYYY') || '-007', 'denetim', 'c1000000-0000-0000-0000-000000000009', 'seviye_2', 'Eski', 'x', 'c1000000-0000-0000-0000-000000000003', public.istanbul_today(), public.istanbul_today()),
  ('NCR-' || to_char(public.istanbul_today(), 'YYYY') || '-99', 'denetim', 'c1000000-0000-0000-0000-000000000009', 'seviye_2', 'Doksan dokuz', 'x', 'c1000000-0000-0000-0000-000000000003', public.istanbul_today(), public.istanbul_today());
insert into public.audits (number, area_id, type, title, planned_date, original_planned_date, lead_auditor_id) values
  ('DNT-2030-004', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Eski', '2030-01-10', '2030-01-10', 'c1000000-0000-0000-0000-000000000004');
alter table public.findings enable trigger findings_before_insert;
alter table public.audits enable trigger audits_guard;

select is(public.record_seq(1), '01', 'sıra en az iki hanelidir');
select is(public.record_seq(100), '100', 'yüzden sonra rakam kesilmez');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('c1000000-0000-0000-0000-000000000005', 'denetim', 'c1000000-0000-0000-0000-000000000009', 'seviye_2', 'Yeni', 'x', 'c1000000-0000-0000-0000-000000000003');
select is((select number from public.findings where id = 'c1000000-0000-0000-0000-000000000005'), 'NCR-' || to_char(public.istanbul_today(), 'YYYY') || '-100',
  'bulgu yıl içindeki NCR sırasından devam eder, BLG numaraları sıraya girmez');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c1000000-0000-0000-0000-000000000006', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Bir', '2030-02-01', 'c1000000-0000-0000-0000-000000000004'),
  ('c1000000-0000-0000-0000-000000000007', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'İki', '2030-03-01', 'c1000000-0000-0000-0000-000000000004'),
  ('c1000000-0000-0000-0000-000000000008', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Ertesi yıl', '2031-01-05', 'c1000000-0000-0000-0000-000000000004');
select results_eq($$ select number from public.audits where area_id = 'c1000000-0000-0000-0000-000000000009' and number like 'REP%' order by number $$,
  $$ values ('REP-QM-2030-01'), ('REP-QM-2030-02'), ('REP-QM-2031-01') $$, 'denetim, planlandığı yılın REP-QM sırasını alır; sıra her yıl 1''den başlar');
select public.cancel_audit('c1000000-0000-0000-0000-000000000007', 'Süreç kaldırıldı');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c1000000-0000-0000-0000-000000000005', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Üç', '2030-04-01', 'c1000000-0000-0000-0000-000000000004');
select is((select number from public.audits where id = 'c1000000-0000-0000-0000-000000000005'), 'REP-QM-2030-03', 'iptal edilen denetimin numarası yeniden kullanılmaz');
update public.audits set planned_date = '2030-02-15', reschedule_reason = 'Program' where id = 'c1000000-0000-0000-0000-000000000006';
select is((select number from public.audits where id = 'c1000000-0000-0000-0000-000000000006'), 'REP-QM-2030-01', 'tarih değişince numara değişmez');
select is((select count(*)::int from public.findings where number like 'BLG-%-007') + (select count(*)::int from public.audits where number = 'DNT-2030-004'), 2,
  'eski numaralar değişmez');

select * from finish();
rollback;
