begin;
select plan(15);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c2000000-0000-0000-0000-000000000001', 'cm@eks.test'), ('c2000000-0000-0000-0000-000000000002', 'am@eks.test'), ('c2000000-0000-0000-0000-000000000003', 'sahip@eks.test'), ('c2000000-0000-0000-0000-000000000004', 'denetci@eks.test');
update public.profiles set active = true where id::text like 'c2000000-%';
insert into public.user_roles (user_id, role) values
  ('c2000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c2000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c2000000-0000-0000-0000-000000000003', 'post_holder'), ('c2000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c2000000-0000-0000-0000-000000000009', 'T-EKS', 'Test sahası', 'c2000000-0000-0000-0000-000000000003');

-- Tasarımdaki süre örneği: tebliğ 01.03.2027.
select is(public.finding_max_due('seviye_1', '2027-03-01'), '2027-03-11'::date, 'Seviye 1 son günü 11.03.2027');
select is(public.finding_max_due('seviye_2', '2027-03-01'), '2027-05-30'::date, 'Seviye 2 son günü 30.05.2027');
select is(public.finding_extension_limit('2027-05-30', '2027-03-01 10:00+03'), '2027-07-14'::date, 'en geç ek süre 14.07.2027');
select is(public.finding_extension_limit('2027-03-12', '2027-03-01 23:30+03'), '2027-03-17'::date, 'tek günlü sürede yarım gün aşağı yuvarlanır');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id, due_date) values
  ('d2000001-0000-0000-0000-000000000000', 'denetim', 'c2000000-0000-0000-0000-000000000009', 'seviye_1', 'S1', 'x', 'c2000000-0000-0000-0000-000000000003', null),
  ('d2000002-0000-0000-0000-000000000000', 'denetim', 'c2000000-0000-0000-0000-000000000009', 'seviye_2', 'S2', 'x', 'c2000000-0000-0000-0000-000000000003', null),
  ('d2000003-0000-0000-0000-000000000000', 'uygunsuzluk_raporu', 'c2000000-0000-0000-0000-000000000009', 'gozlem', 'Süreli gözlem', 'x', 'c2000000-0000-0000-0000-000000000003', public.istanbul_today() + 20),
  ('d2000004-0000-0000-0000-000000000000', 'otorite_denetimi', 'c2000000-0000-0000-0000-000000000009', 'seviye_1', 'SHGM S1', 'x', 'c2000000-0000-0000-0000-000000000003', public.istanbul_today() + 5),
  ('d2000005-0000-0000-0000-000000000000', 'denetim', 'c2000000-0000-0000-0000-000000000009', 'seviye_2', 'Süresi geçen', 'x', 'c2000000-0000-0000-0000-000000000003', null);
reset role;
update public.findings set due_date = public.istanbul_today() - 1 where id = 'd2000005-0000-0000-0000-000000000000';
set local role authenticated;

select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000001-0000-0000-0000-000000000000', public.istanbul_today() + 12, 'x') $$, '23514', 'Seviye 1 bulguya ek süre verilmez (P-QM-007 5.10(1))', 'Seviye 1''e ek süre istenemez');
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000005-0000-0000-0000-000000000000', public.istanbul_today() + 12, 'x') $$, '23514', 'Süresi dolmuş bulguya ek süre verilmez (P-QM-007 5.10(2))', 'süre dolduktan sonra istenemez');
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000002-0000-0000-0000-000000000000', public.istanbul_today() + 136, 'x') $$, '23514', null, 'ilk sürenin yarısından fazlası istenemez');
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000003-0000-0000-0000-000000000000', public.istanbul_today() + 31, 'x') $$, '23514', null, 'süre verilmiş gözlemde de yarı sınırı geçerlidir');
select lives_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000004-0000-0000-0000-000000000000', public.istanbul_today() + 10, 'x') $$, 'otorite bulgusunda denetleyen kuruluşun verdiği süre kaydedilebilir');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d2000002-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 80);
select public.submit_cap('d2000002-0000-0000-0000-000000000000');
select lives_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000002-0000-0000-0000-000000000000', public.istanbul_today() + 135, 'x') $$, 'ilk sürenin yarısı kadar istenebilir');

select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.decide_extension((select id from public.finding_extensions where finding_id = 'd2000002-0000-0000-0000-000000000000'), true, null) $$,
  '23514', 'Ek süre için önce CAP kabul edilmelidir (P-QM-007 5.10(2))', 'CAP kabul edilmeden onaylanamaz');
select public.review_cap('d2000002-0000-0000-0000-000000000000', true, null);
select lives_ok($$ select public.decide_extension((select id from public.finding_extensions where finding_id = 'd2000002-0000-0000-0000-000000000000'), true, null) $$, 'CAP kabulünden sonra onaylanır');
select is((select due_date from public.findings where id = 'd2000002-0000-0000-0000-000000000000'), public.istanbul_today() + 135, 'vade uzar');
select lives_ok($$ select public.decide_extension((select id from public.finding_extensions where finding_id = 'd2000004-0000-0000-0000-000000000000'), true, null) $$, 'otorite bulgusu CAP koşulu olmadan uzar');

select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000002-0000-0000-0000-000000000000', public.istanbul_today() + 136, 'x') $$, '23514', 'Bu bulguya daha önce ek süre verildi; ikinci kez verilmez (P-QM-007 5.10(2))', 'ikinci ek süre istenemez');

select * from finish();
rollback;
