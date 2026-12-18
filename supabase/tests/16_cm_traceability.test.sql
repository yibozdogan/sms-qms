begin;
select plan(6);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('ac000000-0000-0000-0000-000000000001', 'cm@izl.test'),
  ('ac000000-0000-0000-0000-000000000002', 'am@izl.test'),
  ('ac000000-0000-0000-0000-000000000003', 'denetci@izl.test'),
  ('ac000000-0000-0000-0000-000000000004', 'ops@izl.test');
update public.profiles set active = true where id::text like 'ac000000-%';
insert into public.user_roles (user_id, role) values
  ('ac000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('ac000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('ac000000-0000-0000-0000-000000000003', 'staff'),
  ('ac000000-0000-0000-0000-000000000004', 'post_holder');

insert into public.authorities (id, code, name) values ('ad000000-0000-0000-0000-000000000001', 'SHGM-I', 'Test Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('ae000000-0000-0000-0000-000000000001', 'ad000000-0000-0000-0000-000000000001', 'SHT-IZL', 'İzlenebilirlik Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('af000000-0000-0000-0000-000000000001', 'ae000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/i0.pdf'),
  ('af000000-0000-0000-0000-000000000002', 'ae000000-0000-0000-0000-000000000001', 'Rev.1', '2026-06-01', '/A000_Aeroglobe/10_Mevzuat/i1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('b0000000-0000-0000-0000-000000000001', 'af000000-0000-0000-0000-000000000001', 'Madde 5', 1, 'Beş'),
  ('b0000000-0000-0000-0000-000000000002', 'af000000-0000-0000-0000-000000000002', 'Madde 5', 1, 'Beş (yeni)');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"ac000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.audit_areas (id, code, name, manager_id) values
  ('b1000000-0000-0000-0000-000000000001', 'OPS', 'Uçuş operasyonu', 'ac000000-0000-0000-0000-000000000004');
insert into public.auditor_authorizations (auditor_id, area_id) values ('ac000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000001');
insert into public.checklist_templates (id, area_id, title) values ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'Form');
insert into public.checklist_template_items (template_id, sort_order, requirement_id, question) values
  ('b2000000-0000-0000-0000-000000000001', 1, 'b0000000-0000-0000-0000-000000000001', 'Madde 5 uygulanıyor mu?');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('b3000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'plansiz', 'Habersiz', public.istanbul_today(), 'ac000000-0000-0000-0000-000000000003');

select set_config('request.jwt.claims', '{"sub":"ac000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select public.start_audit('b3000000-0000-0000-0000-000000000001');
update public.audit_checklist_items set result = 'uygunsuz' where audit_id = 'b3000000-0000-0000-0000-000000000001';
insert into public.findings (id, source, audit_id, area_id, requirement_id, level, title, description, owner_id) values
  ('b4000000-0000-0000-0000-000000000001', 'denetim', 'b3000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001',
   'b0000000-0000-0000-0000-000000000001', 'seviye_2', 'Madde 5 eksik', 'x', 'ac000000-0000-0000-0000-000000000004');
update public.audit_checklist_items set finding_id = 'b4000000-0000-0000-0000-000000000001' where audit_id = 'b3000000-0000-0000-0000-000000000001';
select public.report_audit('b3000000-0000-0000-0000-000000000001', 'Özet');

select set_config('request.jwt.claims', '{"sub":"ac000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (source, area_id, requirement_id, level, title, description, owner_id) values
  ('uygunsuzluk_raporu', 'b1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000002', 'gozlem', 'Yeni revizyonda gözlem', 'y', 'ac000000-0000-0000-0000-000000000004');

select results_eq($$ select checked_count::int, last_checked_on, nonconform_count::int, finding_count::int, open_finding_count::int
  from public.requirement_cm_status where regulation_code = 'SHT-IZL' and ref = 'Madde 5' $$,
  $$ values (1, public.istanbul_today(), 1, 2, 2) $$,
  'madde özeti revizyonlardan bağımsız olarak denetim ve bulguları toplar');
select is((select count(*)::int from public.requirement_cm_status where regulation_code = 'SHT-IZL'), 1, 'madde başına tek satır');

select set_config('request.jwt.claims', '{"sub":"ac000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select is((select finding_count::int from public.requirement_cm_status where regulation_code = 'SHT-IZL' and ref = 'Madde 5'), 1,
  'sayılar çağıranın görebildiği bulgularla hesaplanır');
select throws_ok($$ select public.escalate_overdue_findings() $$, '42501', null, 'kullanıcı eskalasyon taramasını çalıştıramaz');

reset role;
select set_config('request.jwt.claims', '', true);
-- Vadesi geçmiş gibi göstermek için iç güncelleme (servis rolü)
update public.findings set due_date = public.istanbul_today() - 1 where id = 'b4000000-0000-0000-0000-000000000001';
update public.due_items set due_date = public.istanbul_today() - 1 where source_id = 'b4000000-0000-0000-0000-000000000001';
select is(public.escalate_overdue_findings(), 1, 'süresinde kapanmayan bulgu sorumlu müdüre bildirilir');
select results_eq($$ select n.recipient_id, n.reason from public.notifications n join public.due_items d on d.id = n.due_item_id
  where d.source_id = 'b4000000-0000-0000-0000-000000000001' and n.reason = 'escalation' $$,
  $$ values ('ac000000-0000-0000-0000-000000000002'::uuid, 'escalation') $$, 'bildirim sorumlu müdüre gider');

select * from finish();
rollback;
