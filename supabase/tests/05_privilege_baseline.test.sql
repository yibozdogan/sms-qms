begin;
select plan(18);

-- Eklentilere ait (ör. pgTAP) fonksiyonlar hariç, public şemasındaki uygulama fonksiyonları.
create temporary view app_functions as
select p.oid, p.proname
from pg_catalog.pg_proc p
where p.pronamespace = 'public'::regnamespace
  and not exists (
    select 1 from pg_catalog.pg_depend dep
    where dep.classid = 'pg_catalog.pg_proc'::regclass and dep.objid = p.oid and dep.deptype = 'e'
  );

create temporary view app_relations as
select c.oid, c.relname
from pg_catalog.pg_class c
where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f');

select is(
  (select array_agg(relname::text order by relname) from app_relations
    where has_table_privilege('anon', oid, 'TRIGGER') or has_table_privilege('authenticated', oid, 'TRIGGER')),
  null, 'anon ve authenticated hiçbir public tabloda TRIGGER yetkisine sahip değil'
);
select is(
  (select array_agg(relname::text order by relname) from app_relations
    where has_table_privilege('anon', oid, 'TRUNCATE') or has_table_privilege('authenticated', oid, 'TRUNCATE')),
  null, 'anon ve authenticated hiçbir public tabloyu TRUNCATE edemez'
);
select is(
  (select array_agg(relname::text order by relname) from app_relations
    where current_setting('server_version_num')::int >= 170000
      and (has_table_privilege('anon', oid, 'MAINTAIN') or has_table_privilege('authenticated', oid, 'MAINTAIN'))),
  null, 'anon ve authenticated hiçbir public tabloda MAINTAIN yetkisine sahip değil (PG17+; eski sürümde geçerli değil)'
);
select is(
  (select array_agg(relname::text order by relname) from app_relations
    where has_table_privilege('anon', oid, 'REFERENCES') or has_table_privilege('authenticated', oid, 'REFERENCES')),
  null, 'anon ve authenticated hiçbir public tabloda REFERENCES yetkisine sahip değil'
);
select is(
  (select array_agg(relname::text order by relname) from app_relations
    where has_table_privilege('anon', oid, 'SELECT, INSERT, UPDATE, DELETE')),
  null, 'anon hiçbir public tablo/görünüme erişemez'
);
select is(
  (select array_agg(proname::text order by proname) from app_functions
    where has_function_privilege('anon', oid, 'EXECUTE')),
  null, 'anon hiçbir public fonksiyonu çalıştıramaz'
);
select is(
  (select array_agg(distinct proname::text order by proname::text) from app_functions
    where has_function_privilege('authenticated', oid, 'EXECUTE')),
  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'activate_checklist_document', 'add_audit_observation', 'add_audit_question', 'add_audit_questionnaire', 'add_provider_approval', 'add_provider_document', 'add_provider_feedback', 'add_provider_finding', 'add_provider_finding_document', 'add_provider_incident', 'add_provider_report', 'add_provider_service', 'approve_audit_program', 'approved_provider_list', 'audit_provider', 'business_day_after', 'can_add_evidence', 'can_open_providers', 'can_see_audit', 'can_see_finding', 'can_see_provider', 'can_see_provider_service', 'can_upload_provider_document', 'cancel_audit', 'cancel_provider_audit', 'change_provider_audit', 'check_provider_approval', 'confirm_finding_delivery', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'decide_provider_operation', 'decide_provider_report', 'decide_provider_status', 'decide_provider_suggestion', 'enable_level_escalation', 'evidence_path_item', 'extend_provider_interval', 'finding_extension_limit', 'finish_provider_audit', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'load_checklist_document', 'load_checklist_documents', 'mark_cap_implemented', 'my_due_counts', 'object_provider_report', 'plan_provider_audit', 'provider_audit_due', 'provider_audit_method_error', 'provider_path_owner', 'provider_report', 'provider_service_blocks', 'provider_service_listed', 'provider_suggestions', 'record_effectiveness', 'record_seq', 'reject_provider_suggestion', 'report_audit', 'report_level1_now', 'report_station_traffic', 'resolve_provider_incident', 'review_cap', 'revise_provider_report', 'save_provider_contract', 'setup_provider_areas', 'start_audit', 'submit_cap', 'submit_provider_report', 'verify_finding', 'void_provider_document'],
  'authenticated yalnızca izinli yardımcı fonksiyonları çalıştırabilir'
);
select is(
  (select array_agg(proname::text order by proname) from app_functions
    where has_function_privilege('service_role', oid, 'EXECUTE')
      and proname in ('enable_audit', 'enable_server_timestamps', 'set_server_timestamps', 'audit_trigger',
                      'audit_log_immutable', 'audit_log_insert_guard', 'due_items_completion',
                      'due_items_insert_guard', 'due_items_owner_guard', 'handle_new_user',
                      'requirements_guard', 'requirements_delete_guard', 'regulation_revisions_guard', 'regulation_revision_activated',
                      'findings_before_insert', 'findings_before_update', 'findings_sync_due_item', 'due_items_finding_guard',
                      'corrective_actions_guard', 'finding_extensions_before_insert', 'finding_max_due',
                      'audits_guard', 'audits_sync_due_item', 'audit_programs_guard', 'audit_checklist_items_guard', 'findings_audit_guard', 'audit_evidence_files_guard',
                      'assert_extension_allowed', 'escalate_level2_findings', 'effectiveness_due', 'audits_sync_effectiveness', 'effectiveness_sync_due_item', 'findings_follow_up_link',
                      'requirement_authority_code',
                      'provider_area_code', 'provider_service_for_edit', 'insert_provider_document', 'first_active_with_role', 'apply_provider_status',
                      'sync_provider_approval_items', 'provider_approvals_changed',
                      'can_query_provider_service', 'audits_guard_provider', 'provider_report_objected', 'findings_before_insert_provider', 'insert_provider_finding', 'findings_provider_items', 'provider_effectiveness_due', 'effectiveness_provider_due', 'is_provider_due_item', 'provider_decision_closes_items', 'sync_provider_overdue_items', 'notify_provider_interval_limit', 'audit_items_provider_guard', 'provider_audit_for_edit', 'check_report_data', 'provider_report_content', 'audits_provider_items',
                      'checklist_document_guard', 'checklist_document_items_guard',
                      'provider_reasons', 'provider_status_rank', 'provider_suggestion_rows', 'sync_provider_suggestions', 'provider_suggestion_changed', 'assert_reasons_seen',
                      'sync_provider_audit_plan_items', 'provider_audit_plan_changed', 'open_provider_quarter_report')),
  null, 'service_role şema/tetikleyici fonksiyonlarını çalıştıramaz'
);

-- Varsayılan ayrıcalıklar: migration ile sonradan eklenen tablo/fonksiyon da aynı tabana uyar.
create table public.zz_priv_probe (id int);
create function public.zz_priv_probe_fn() returns int language sql as $$ select 1 $$;
select is(has_table_privilege('authenticated', 'public.zz_priv_probe', 'TRIGGER'), false, 'yeni tabloda authenticated TRIGGER yetkisi almaz');
select is(has_table_privilege('authenticated', 'public.zz_priv_probe', 'TRUNCATE'), false, 'yeni tabloda authenticated TRUNCATE yetkisi almaz');
select is(has_table_privilege('anon', 'public.zz_priv_probe', 'SELECT'), false, 'yeni tabloda anon SELECT yetkisi almaz');
select is(has_function_privilege('anon', 'public.zz_priv_probe_fn()', 'EXECUTE'), false, 'yeni fonksiyonu anon çalıştıramaz');

set local role anon;
select throws_ok($$ select public.enable_audit('public.profiles') $$, '42501', null, 'anon enable_audit çağıramaz');
select throws_ok($$ select public.enable_server_timestamps('public.profiles') $$, '42501', null, 'anon enable_server_timestamps çağıramaz');
reset role;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","aal":"aal2"}', true);
select throws_ok($$ select public.enable_audit('public.profiles') $$, '42501', null, 'authenticated enable_audit çağıramaz');
select throws_ok($$ select public.enable_server_timestamps('public.profiles') $$, '42501', null, 'authenticated enable_server_timestamps çağıramaz');
select throws_ok(
  $$ create trigger zz_evil before update on public.profiles for each row execute function public.set_server_timestamps() $$,
  '42501', null, 'authenticated public tablolara tetikleyici ekleyemez'
);
reset role;

-- enable_server_timestamps idempotenttir ve tırnaklanmış adla tek tetikleyici bırakır.
do $$ begin perform public.enable_server_timestamps('public.profiles'); end $$;
select is(
  (select count(*)::int from pg_catalog.pg_trigger
    where tgrelid = 'public.profiles'::regclass and tgname = 'ts_profiles' and not tgisinternal),
  1, 'enable_server_timestamps tekrar çağrıldığında tetikleyiciyi çoğaltmaz'
);

select * from finish();
rollback;
