begin;
select plan(20);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c4000000-0000-0000-0000-000000000001', 'cm@etk.test'), ('c4000000-0000-0000-0000-000000000002', 'am@etk.test'), ('c4000000-0000-0000-0000-000000000003', 'sahip@etk.test'), ('c4000000-0000-0000-0000-000000000004', 'denetci@etk.test');
update public.profiles set active = true where id::text like 'c4000000-%';
insert into public.user_roles (user_id, role) values
  ('c4000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c4000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c4000000-0000-0000-0000-000000000003', 'post_holder'), ('c4000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c4000000-0000-0000-0000-000000000009', 'T-ETK', 'Test sahası', 'c4000000-0000-0000-0000-000000000003');
insert into public.auditor_authorizations (auditor_id, area_id) values ('c4000000-0000-0000-0000-000000000004', 'c4000000-0000-0000-0000-000000000009');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('d4000001-0000-0000-0000-000000000000', 'denetim', 'c4000000-0000-0000-0000-000000000009', 'seviye_1', 'Bir', 'x', 'c4000000-0000-0000-0000-000000000003'),
  ('d4000002-0000-0000-0000-000000000000', 'denetim', 'c4000000-0000-0000-0000-000000000009', 'seviye_2', 'İki', 'x', 'c4000000-0000-0000-0000-000000000003'),
  ('d4000003-0000-0000-0000-000000000000', 'uygunsuzluk_raporu', 'c4000000-0000-0000-0000-000000000009', 'gozlem', 'Gözlem', 'x', 'c4000000-0000-0000-0000-000000000003');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d4000001-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 5);
select public.submit_cap('d4000001-0000-0000-0000-000000000000'); select public.review_cap('d4000001-0000-0000-0000-000000000000', true, null); select public.mark_cap_implemented('d4000001-0000-0000-0000-000000000000', 'yapıldı'); select public.verify_finding('d4000001-0000-0000-0000-000000000000', true, 'Kanıt görüldü');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d4000002-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 5);
select public.submit_cap('d4000002-0000-0000-0000-000000000000'); select public.review_cap('d4000002-0000-0000-0000-000000000000', true, null); select public.mark_cap_implemented('d4000002-0000-0000-0000-000000000000', 'yapıldı'); select public.verify_finding('d4000002-0000-0000-0000-000000000000', true, 'Kanıt görüldü');
select public.verify_finding('d4000003-0000-0000-0000-000000000000', true, 'Kapandı');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000001-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '3 months')::date, 'Seviye 1 kapanıştan 3 ay sonra değerlendirilir');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000002-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '12 months')::date, 'planlı denetim yoksa Seviye 2 en geç 12 ayda değerlendirilir');
select is((select count(*)::int from public.finding_effectiveness_checks where finding_id = 'd4000003-0000-0000-0000-000000000000'), 0, 'gözlem için değerlendirme açılmaz');
select results_eq($$ select d.kind::text, d.due_date, d.state::text from public.due_items d join public.finding_effectiveness_checks c on c.id = d.source_id where c.finding_id = 'd4000001-0000-0000-0000-000000000000' $$,
  $$ values ('effectiveness', (public.istanbul_today() + interval '3 months')::date, 'open') $$, 'değerlendirme için vadeli iş açılır');

insert into public.audit_programs (id, title, period_start, period_end) values
  ('c4000000-0000-0000-0000-000000000005', 'P', public.istanbul_today(), (public.istanbul_today() + interval '1 year' - interval '1 day')::date);
insert into public.audits (id, program_id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c4000000-0000-0000-0000-000000000006', 'c4000000-0000-0000-0000-000000000005', 'c4000000-0000-0000-0000-000000000009', 'planli', 'Yıllık', public.istanbul_today() + 60, 'c4000000-0000-0000-0000-000000000004');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000002-0000-0000-0000-000000000000'), public.istanbul_today() + 60, 'Seviye 2 sahanın sonraki planlı denetimine çekilir');
update public.audits set planned_date = public.istanbul_today() + 70, reschedule_reason = 'Program' where id = 'c4000000-0000-0000-0000-000000000006';
select is((select d.due_date from public.due_items d join public.finding_effectiveness_checks c on c.id = d.source_id where c.finding_id = 'd4000002-0000-0000-0000-000000000000'), public.istanbul_today() + 70, 'denetim ertelenince iş de kayar');
select public.cancel_audit('c4000000-0000-0000-0000-000000000006', 'Süreç kaldırıldı');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000002-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '12 months')::date, 'denetim iptal edilince 12 ay sınırına döner');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000001-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '3 months')::date, 'Seviye 1 tarihi denetimden etkilenmez');

select throws_ok($$ update public.finding_effectiveness_checks set result = 'etkin' $$, '42501', null, 'sonuç doğrudan yazılamaz');
select throws_ok($$ update public.due_items set state = 'done' where kind = 'effectiveness' $$, '42501', null, 'değerlendirme işi Görevlerim''den kapatılamaz');
select throws_ok($$ select public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, ' ') $$, '23514', null, 'açıklama zorunludur');
select throws_ok($$ select public.record_effectiveness('d4000002-0000-0000-0000-000000000000', false, 'Tekrarlıyor') $$, '23514', 'Yeni bulgunun seviyesini seçin (Seviye 1 veya Seviye 2)', 'etkisiz sonuçta seviye zorunludur');
select set_config('request.jwt.claims', '{"sub":"c4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, 'Tamam') $$, '42501', null, 'bulgu sahibi değerlendiremez');
select set_config('request.jwt.claims', '{"sub":"c4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, 'Tekrar yok'), null, 'etkin sonuç yeni bulgu açmaz');
select is((select d.state::text from public.due_items d join public.finding_effectiveness_checks c on c.id = d.source_id where c.finding_id = 'd4000001-0000-0000-0000-000000000000'), 'done', 'sonuç girilince iş kapanır');
select throws_ok($$ select public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, 'Yine') $$, '23514', 'Bekleyen etkinlik değerlendirmesi yok', 'değerlendirme bir kez yapılır');
select isnt(public.record_effectiveness('d4000002-0000-0000-0000-000000000000', false, 'Aynı eksik üç kayıtta görüldü', 'seviye_1'), null, 'etkisiz sonuç yeni NCR açar');
select results_eq($$ select n.level::text, n.repeat_of_id, n.status::text, s.follow_up_number = n.number
  from public.findings_status s join public.findings n on n.id = s.follow_up_id where s.id = 'd4000002-0000-0000-0000-000000000000' $$,
  $$ values ('seviye_1', 'd4000002-0000-0000-0000-000000000000'::uuid, 'acik', true) $$, 'yeni NCR önceki bulguya bağlanır');
select is((select status::text from public.findings where id = 'd4000002-0000-0000-0000-000000000000'), 'kapandi', 'önceki bulgu kapalı kalır');
insert into public.findings (id, source, area_id, level, title, description, owner_id) values ('d4000004-0000-0000-0000-000000000000', 'denetim', 'c4000000-0000-0000-0000-000000000009', 'seviye_2', 'Bağımsız', 'x', 'c4000000-0000-0000-0000-000000000003');
select is((select repeat_of_id from public.findings where id = 'd4000004-0000-0000-0000-000000000000'), null, 'sonraki bağımsız bulgu eskisine bağlanmaz');

select * from finish();
rollback;
