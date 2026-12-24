begin;
select plan(22);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c3000000-0000-0000-0000-000000000001', 'cm@yuk.test'), ('c3000000-0000-0000-0000-000000000002', 'am@yuk.test'), ('c3000000-0000-0000-0000-000000000003', 'sahip@yuk.test'), ('c3000000-0000-0000-0000-000000000004', 'denetci@yuk.test');
update public.profiles set active = true where id::text like 'c3000000-%';
insert into public.user_roles (user_id, role) values
  ('c3000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c3000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c3000000-0000-0000-0000-000000000003', 'post_holder'), ('c3000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c3000000-0000-0000-0000-000000000009', 'T-YUK', 'Test sahası', 'c3000000-0000-0000-0000-000000000003');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
insert into public.auditor_authorizations (auditor_id, area_id) values
  ('c3000000-0000-0000-0000-000000000004', 'c3000000-0000-0000-0000-000000000009');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c3000000-0000-0000-0000-000000000005', 'c3000000-0000-0000-0000-000000000009', 'tedarikci', 'Tedarikçi', public.istanbul_today(), 'c3000000-0000-0000-0000-000000000004');
update public.audits set status = 'yurutuluyor', started_at = now() where id = 'c3000000-0000-0000-0000-000000000005';
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
update public.finding_rule_settings set escalation_enabled_at = null, escalation_enabled_by = null;
update public.findings set due_date = public.istanbul_today() + 30 where level = 'seviye_2' and status <> 'kapandi' and due_date < public.istanbul_today();
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id, due_date) values
  ('d3000001-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Geçmiş 1', 'x', 'c3000000-0000-0000-0000-000000000003', null),
  ('d3000002-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Bugün dolan', 'x', 'c3000000-0000-0000-0000-000000000003', public.istanbul_today()),
  ('d3000003-0000-0000-0000-000000000000', 'otorite_denetimi', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'SHGM', 'x', 'c3000000-0000-0000-0000-000000000003', null),
  ('d3000004-0000-0000-0000-000000000000', 'uygunsuzluk_raporu', 'c3000000-0000-0000-0000-000000000009', 'gozlem', 'Süreli gözlem', 'x', 'c3000000-0000-0000-0000-000000000003', public.istanbul_today() + 5),
  ('d3000005-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Sonradan geçen', 'x', 'c3000000-0000-0000-0000-000000000003', null),
  ('d3000006-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Yedi gün kalan', 'x', 'c3000000-0000-0000-0000-000000000003', public.istanbul_today() + 7);
insert into public.findings (id, source, audit_id, area_id, level, title, description, owner_id) values
  ('d3000008-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000005', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Tedarikçi', 'x', 'c3000000-0000-0000-0000-000000000003');
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
insert into public.finding_extensions (finding_id, requested_due_date, reason) values
  ('d3000001-0000-0000-0000-000000000000', public.istanbul_today() + 100, 'Bekleyen'), ('d3000006-0000-0000-0000-000000000000', public.istanbul_today() + 9, 'Yedi gün kala');
reset role;
select set_config('request.jwt.claims', '', true);
update public.findings set due_date = public.istanbul_today() - 1 where id in ('d3000001-0000-0000-0000-000000000000', 'd3000003-0000-0000-0000-000000000000', 'd3000004-0000-0000-0000-000000000000', 'd3000008-0000-0000-0000-000000000000');

-- Kural kapalıyken yalnız hatırlatma çalışır.
select is(public.run_finding_rules(), 0, 'kural açılmadan bulgu yükselmez');
select is((select level::text from public.findings where id = 'd3000001-0000-0000-0000-000000000000'), 'seviye_2', 'süresi geçmiş bulgu habersiz yükselmez');
select results_eq($$ select n.recipient_id from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id::text like 'c3000000-%' and n.reason = 'extension_pending' and d.source_id = 'd3000006-0000-0000-0000-000000000000' $$, $$ values ('c3000000-0000-0000-0000-000000000001'::uuid) $$, 'karar bekleyen ek süre 7 gün kala Direktör''e hatırlatılır');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.enable_level_escalation(array['d3000001-0000-0000-0000-000000000000']::uuid[]) $$, '42501', null, 'bulgu sahibi kuralı açamaz');
select throws_ok($$ select public.run_finding_rules() $$, '42501', null, 'kullanıcı günlük kuralı çalıştıramaz');
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.enable_level_escalation(array['d3000001-0000-0000-0000-000000000000']::uuid[]) $$, '42501', null, 'sorumlu müdür kuralı açamaz');
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq($$ select id from public.findings_to_escalate where owner_id = 'c3000000-0000-0000-0000-000000000003' $$, $$ values ('d3000001-0000-0000-0000-000000000000'::uuid) $$,
  'liste yalnız süresi geçmiş iç Seviye 2 bulguları içerir');
select throws_ok($$ select public.enable_level_escalation('{}'::uuid[]) $$, '23514', 'Liste değişti; sayfayı yenileyip yeniden inceleyin', 'görülmeyen bulgu varken kural açılmaz');
select is(public.enable_level_escalation(array(select id from public.findings_to_escalate)), 1, 'Direktör listeyi onaylayınca bulgu yükselir');
select throws_ok($$ select public.enable_level_escalation('{}'::uuid[]) $$, '23514', 'Yükseltme kuralı zaten açık', 'kural ikinci kez açılmaz');
select results_eq($$ select level::text, due_date, escalated_at is not null, status::text from public.findings where id = 'd3000001-0000-0000-0000-000000000000' $$,
  $$ values ('seviye_1', public.istanbul_today() - 1, true, 'acik') $$, 'Seviye 1 olur, yeni süre verilmez');
select results_eq($$ select decision::text, decided_by, decision_note from public.finding_extensions where finding_id = 'd3000001-0000-0000-0000-000000000000' $$,
  $$ values ('reddedildi', null::uuid, 'Süre karar verilmeden doldu; bulgu Seviye 1''e yükseldi.') $$, 'karar bekleyen talep yükseltmeyi durdurmaz ve kapanır');
select throws_ok($$ update public.findings set level = 'seviye_2' where id = 'd3000001-0000-0000-0000-000000000000' $$, '23514', 'Süresi geçtiği için yükseltilmiş bulgunun seviyesi değiştirilemez', 'yükseltme elle geri alınamaz');
select throws_ok($$ update public.findings set escalated_at = null where id = 'd3000001-0000-0000-0000-000000000000' $$, '42501', null, 'yükseltme zamanı kullanıcı tarafından değiştirilemez');

select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d3000001-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 3);
select lives_ok($$ select public.submit_cap('d3000001-0000-0000-0000-000000000000') $$, 'süresi geçmiş bulgunun CAP''i yine sunulabilir');

reset role;
select set_config('request.jwt.claims', '', true);
select results_eq($$ select n.recipient_id from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id::text like 'c3000000-%' and n.reason = 'level_raised' and d.source_id = 'd3000001-0000-0000-0000-000000000000' order by 1 $$, $$ values ('c3000000-0000-0000-0000-000000000001'::uuid), ('c3000000-0000-0000-0000-000000000002'::uuid) $$, 'sorumlu müdüre ve Direktör''e hemen bildirilir');
update public.findings set due_date = public.istanbul_today() - 1 where id = 'd3000005-0000-0000-0000-000000000000';
select is(public.run_finding_rules(), 1, 'kural açıkken günlük tarama süresi geçen bulguyu yükseltir');
select is(public.run_finding_rules(), 0, 'aynı gün ikinci çalışma yeni işlem yapmaz');
select results_eq($$ select level::text from public.findings where id in ('d3000002-0000-0000-0000-000000000000', 'd3000003-0000-0000-0000-000000000000', 'd3000004-0000-0000-0000-000000000000') order by id $$,
  $$ values ('seviye_2'), ('seviye_2'), ('gozlem') $$, 'son günü bugün olan, otorite bulgusu ve gözlem yükselmez');
select results_eq($$ select level::text, escalated_at is null from public.findings where id = 'd3000008-0000-0000-0000-000000000000' $$,
  $$ values ('seviye_2', true) $$, 'süresi geçen tedarikçi bulgusu yükselmez');
select is((select count(*)::int from cron.job where jobname = 'run-finding-rules'), 1, 'günlük iş tanımlı');

-- Süresi geçen Seviye 1, sorumlu müdüre ilk gün bir kez bildirilir (haftalık bildirim ayrıca sürer).
insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('d3000007-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_1', 'Geciken S1', 'x', 'c3000000-0000-0000-0000-000000000003');
update public.findings set due_date = public.istanbul_today() - 1 where id = 'd3000007-0000-0000-0000-000000000000';
select public.run_finding_rules();
select public.run_finding_rules();
select results_eq($$ select n.recipient_id, count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id::text like 'c3000000-%' and n.reason = 'escalation' and d.source_id = 'd3000007-0000-0000-0000-000000000000' group by 1 $$,
  $$ values ('c3000000-0000-0000-0000-000000000002'::uuid, 1) $$, 'süresi geçen Seviye 1 sorumlu müdüre ilk gün bildirilir');

select * from finish();
rollback;
