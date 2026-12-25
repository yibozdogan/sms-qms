-- Sağlayıcı denetiminin yapılması, bitirilmesi ve raporu (P-QM-013 5.8, F-QM-013).

alter table public.audit_checklist_items add column proposed_level public.finding_level check (proposed_level <> 'gozlem');
grant update (proposed_level) on public.audit_checklist_items to authenticated;

alter table public.audits
  add column report_data jsonb not null default '{}',
  add column report_due_on date,
  add column report_sent_at timestamptz,
  add column report_return_note text,
  add column report_approved_by uuid references public.profiles(id);

-- Onaylanan her rapor sürümü değişmez kopyadır; düzeltme yeni revizyondur.
create table public.audit_report_revisions (
  id uuid primary key default gen_random_uuid(),
  audit_id uuid not null references public.audits(id),
  revision integer not null check (revision >= 0),
  content jsonb not null,
  reason text,
  approved_by uuid not null references public.profiles(id),
  approved_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (audit_id, revision),
  check (revision = 0 or nullif(btrim(reason), '') is not null)
);
alter table public.audit_report_revisions enable row level security;
revoke all on public.audit_report_revisions from anon;
revoke insert, update, delete, truncate on public.audit_report_revisions from authenticated;
create policy audit_report_revisions_aal2 on public.audit_report_revisions as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2());
create policy audit_report_revisions_active on public.audit_report_revisions as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user());
create policy audit_report_revisions_select on public.audit_report_revisions for select to authenticated using (public.can_see_audit(audit_id));
select public.enable_server_timestamps('public.audit_report_revisions');
select public.enable_audit('public.audit_report_revisions');

----------------------------------------------------------------------------
-- Kontrol listesi: U / UD / UY / S
----------------------------------------------------------------------------

create or replace function public.audit_items_provider_guard()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from public.audits a where a.id = new.audit_id and a.provider_service_id is not null) then
    if new.result = 'gozlem' then
      raise exception 'Sağlayıcı denetiminde gözlem ayrı kayıt olarak eklenir' using errcode = '23514';
    end if;
    if old.finding_id is not null and (new.result, new.evidence_note, new.proposed_level, new.finding_id) is distinct from (old.result, old.evidence_note, old.proposed_level, old.finding_id) then
      raise exception 'Bulgusu açılmış satır değiştirilemez' using errcode = '23514';
    end if;
    if new.result is distinct from 'uygunsuz' then new.proposed_level := null; end if;
  elsif new.result = 'sorulmadi' or new.proposed_level is not null then
    raise exception 'S sonucu ve bulgu seviyesi yalnız sağlayıcı denetiminde kullanılır' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger audit_items_provider_guard before update on public.audit_checklist_items
  for each row execute function public.audit_items_provider_guard();

-- Baş denetçi veya Direktör; denetim satırını kilitler.
create or replace function public.provider_audit_for_edit(p_audit uuid, p_status public.audit_status)
returns public.audits language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
begin
  select * into a from public.audits where id = p_audit and provider_service_id is not null for update;
  if a.id is null or not (a.lead_auditor_id = auth.uid() or public.has_role('compliance_manager')) then
    raise exception 'Bu işlemi baş denetçi veya Emniyet ve Uyumluluk İzleme Direktörü yapar' using errcode = '42501';
  end if;
  if a.status <> p_status then
    raise exception 'Denetim bu işlem için uygun aşamada değil; sayfayı yenileyin' using errcode = '23514';
  end if;
  return a;
end $$;

-- "Seviye 1'i hemen bildir": NCR, hizmet engeli ve Direktör bildirimi denetim bitmeden doğar (5.8(4)).
create or replace function public.report_level1_now(p_item uuid, p_description text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  i public.audit_checklist_items;
  a public.audits;
  fid uuid;
begin
  select * into i from public.audit_checklist_items where id = p_item;
  a := public.provider_audit_for_edit(i.audit_id, 'yurutuluyor');
  select * into i from public.audit_checklist_items where id = p_item for update;
  if i.finding_id is not null then
    raise exception 'Bu satırın bulgusu zaten açık' using errcode = '23514';
  end if;
  fid := public.insert_provider_finding(a.provider_service_id, a.id, i.requirement_id, 'seviye_1', i.question, p_description);
  update public.audit_checklist_items set result = 'uygunsuz', evidence_note = btrim(p_description), proposed_level = 'seviye_1', finding_id = fid,
         answered_by = auth.uid(), answered_at = now() where id = i.id;
  return fid;
end $$;

create or replace function public.add_audit_observation(p_audit uuid, p_title text, p_description text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits := public.provider_audit_for_edit(p_audit, 'yurutuluyor');
begin
  return public.insert_provider_finding(a.provider_service_id, a.id, null, 'gozlem', p_title, p_description);
end $$;

-- Yazılı denetimin doldurulmuş F-QM-012 formu.
create or replace function public.add_audit_questionnaire(p_audit uuid, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits := public.provider_audit_for_edit(p_audit, 'yurutuluyor');
  did uuid := public.insert_provider_document(a.provider_service_id, 'f_qm_012', p_doc);
begin
  update public.provider_documents set audit_id = a.id where id = did;
end $$;
create or replace function public.can_upload_provider_document(p_provider uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.service_providers p where p.id = p_provider)
     and (public.has_role('compliance_manager') or public.has_role('accountable_manager')
          or (public.is_aal2() and public.is_active_user() and exists (
                select 1 from public.provider_services s join public.audit_areas a on a.id = s.area_id
                 where s.provider_id = p_provider and (a.manager_id = auth.uid()
                   or exists (select 1 from public.audits d where d.provider_service_id = s.id and d.lead_auditor_id = auth.uid() and d.status = 'yurutuluyor')))));
$$;
create policy provider_documents_audit on public.provider_documents for select to authenticated using (audit_id is not null and public.can_see_audit(audit_id));

create or replace function public.finish_provider_audit(p_audit uuid, p_performed_on date)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits := public.provider_audit_for_edit(p_audit, 'yurutuluyor');
  missing text;
  i record;
  day date := coalesce(p_performed_on, (a.started_at at time zone 'Europe/Istanbul')::date);
begin
  if day > public.istanbul_today() or day < (a.started_at at time zone 'Europe/Istanbul')::date then
    raise exception 'Denetimin yapıldığı gün, başladığı gün ile bugün arasında olmalı' using errcode = '23514';
  end if;
  select string_agg(x.sort_order::text, ', ' order by x.sort_order) into missing from public.audit_checklist_items x
   where x.audit_id = a.id and (x.result is null or (x.result <> 'uygun' and nullif(btrim(x.evidence_note), '') is null) or (x.result = 'uygunsuz' and x.proposed_level is null));
  if missing is not null then
    raise exception 'Eksik maddeler: %. Yanıtı, UD''de bulguyu ve seviyesini, UY ve S''de gerekçeyi tamamlayın', missing using errcode = '23514';
  end if;
  if a.method = 'yazili' and not exists (select 1 from public.provider_documents d where d.audit_id = a.id and d.type = 'f_qm_012' and d.state = 'guncel') then
    raise exception 'Yazılı denetimde firmanın doldurduğu F-QM-012 formunu ekleyin' using errcode = '23514';
  end if;
  for i in select x.* from public.audit_checklist_items x where x.audit_id = a.id and x.result = 'uygunsuz' and x.finding_id is null order by x.sort_order loop
    update public.audit_checklist_items set finding_id = public.insert_provider_finding(a.provider_service_id, a.id, i.requirement_id, i.proposed_level, i.question, i.evidence_note)
     where id = i.id;
  end loop;
  update public.audits set status = 'tamamlandi', performed_on = day, report_due_on = public.business_day_after(day, 5) where id = a.id;
end $$;

----------------------------------------------------------------------------
-- Rapor (F-QM-013)
----------------------------------------------------------------------------

create or replace function public.check_report_data(p jsonb)
returns void language plpgsql immutable set search_path = public, pg_temp as $$
declare
  k text;
begin
  if nullif(btrim(p->>'summary'), '') is null or nullif(btrim(p->>'representatives'), '') is null then
    raise exception 'Görüşülen firma temsilcilerini ve değerlendirme özetini yazın' using errcode = '23514';
  end if;
  foreach k in array array['approval_valid', 'scope_covers', 'audit_right', 'authority_right', 'closure_terms', 'approval_notice', 'safety_notice'] loop
    if coalesce(p->'checks'->>k, '') not in ('evet', 'hayir', 'uygun_degil') then
      raise exception 'Onay ve sözleşme kontrolündeki bütün satırları yanıtlayın' using errcode = '23514';
    end if;
  end loop;
end $$;

-- Raporun o andaki içeriği. Onayda bu sonuç olduğu gibi saklanır.
create or replace function public.provider_report_content(p_audit uuid)
returns jsonb language sql stable security definer set search_path = public, pg_temp as $$
  select jsonb_build_object(
    'number', a.number, 'purpose', a.purpose, 'method', a.method, 'unscheduled_reason', a.unscheduled_reason, 'performed_on', a.performed_on, 'planned_date', a.planned_date,
    'program', (select g.title from public.audit_programs g where g.id = a.program_id),
    'lead_auditor', l.full_name, 'summary', a.report_summary, 'data', a.report_data,
    'provider', jsonb_build_object('name', p.name, 'country', p.country, 'city', p.city, 'station', s.station, 'service_type', s.service_type, 'scope', s.scope,
      'approval_state', s.approval_state, 'tier', s.tier, 'status', s.status, 'area_code', r.code, 'manager', m.full_name, 'service_started_on', s.service_started_on),
    'approvals', coalesce((select jsonb_agg(jsonb_build_object('name', x.name, 'authority', x.authority, 'number', x.number, 'valid_until', x.valid_until) order by x.name)
       from public.provider_approvals x where x.service_id = s.id and not exists (select 1 from public.provider_approvals n where n.replaces_id = x.id)), '[]'),
    'checklist', (select t.title from public.checklist_templates t where t.area_id = a.area_id and t.created_at <= a.started_at order by t.created_at desc limit 1),
    'items', coalesce((select jsonb_agg(jsonb_build_object('no', i.sort_order, 'question', i.question, 'result', i.result, 'note', i.evidence_note,
         'ref', (select g.code || ' ' || q.ref from public.requirements q join public.regulation_revisions v on v.id = q.revision_id join public.regulations g on g.id = v.regulation_id where q.id = i.requirement_id),
         'files', (select count(*) from public.audit_evidence_files e where e.item_id = i.id)) order by i.sort_order)
       from public.audit_checklist_items i where i.audit_id = a.id), '[]'),
    'findings', coalesce((select jsonb_agg(jsonb_build_object('number', f.number, 'title', f.title, 'description', f.description, 'level', f.level, 'due_date', f.due_date, 'item', i.sort_order) order by f.number)
       from public.findings f left join public.audit_checklist_items i on i.finding_id = f.id where f.audit_id = a.id), '[]'))
    from public.audits a join public.provider_services s on s.id = a.provider_service_id join public.service_providers p on p.id = s.provider_id
    join public.audit_areas r on r.id = s.area_id join public.profiles m on m.id = r.manager_id join public.profiles l on l.id = a.lead_auditor_id
   where a.id = p_audit;
$$;

-- Onaylı raporda saklanan sürüm, öncesinde taslak. p_revision boşsa son sürüm.
create or replace function public.provider_report(p_audit uuid, p_revision integer)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v record;
begin
  if not (public.is_aal2() and public.is_active_user() and public.can_see_audit(p_audit)) then return null; end if;
  select r.revision, r.reason, r.content, r.approved_at, p.full_name into v from public.audit_report_revisions r join public.profiles p on p.id = r.approved_by
   where r.audit_id = p_audit and (p_revision is null or r.revision = p_revision) order by r.revision desc limit 1;
  if found then
    return v.content || jsonb_build_object('revision', v.revision, 'revision_reason', v.reason, 'approved_at', v.approved_at, 'approved_by', v.full_name);
  end if;
  return public.provider_report_content(p_audit);
end $$;

create or replace function public.submit_provider_report(p_audit uuid, p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits := public.provider_audit_for_edit(p_audit, 'tamamlandi');
begin
  perform public.check_report_data(p);
  update public.audits set status = 'onay_bekliyor', report_summary = btrim(p->>'summary'), report_data = p - 'summary', report_sent_at = now(), report_return_note = null where id = a.id;
end $$;

create or replace function public.decide_provider_report(p_audit uuid, p_approve boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Raporu yalnız Emniyet ve Uyumluluk İzleme Direktörü onaylar' using errcode = '42501';
  end if;
  a := public.provider_audit_for_edit(p_audit, 'onay_bekliyor');
  if p_approve is not true then
    if nullif(btrim(p_note), '') is null then
      raise exception 'İade gerekçesini yazın' using errcode = '23514';
    end if;
    update public.audits set status = 'tamamlandi', report_return_note = btrim(p_note) where id = a.id;
    return;
  end if;
  update public.audits set status = 'raporlandi', reported_at = now(), report_approved_by = auth.uid() where id = a.id;
  insert into public.audit_report_revisions (audit_id, revision, content, approved_by) values (a.id, 0, public.provider_report_content(a.id), auth.uid());
  -- 24 aya uzatma önceki denetime dayanıyordu; yeni denetimle düşer.
  if a.purpose in ('ilk', 'periyodik') then
    update public.provider_services set interval_audit_id = null, interval_reason = null, interval_extended_by = null where id = a.provider_service_id;
  end if;
end $$;

create or replace function public.revise_provider_report(p_audit uuid, p jsonb, p_reason text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Raporu yalnız Emniyet ve Uyumluluk İzleme Direktörü düzeltir' using errcode = '42501';
  end if;
  a := public.provider_audit_for_edit(p_audit, 'raporlandi');
  if nullif(btrim(p_reason), '') is null then
    raise exception 'Düzeltme gerekçesini yazın' using errcode = '23514';
  end if;
  perform public.check_report_data(p);
  update public.audits set report_summary = btrim(p->>'summary'), report_data = p - 'summary' where id = a.id;
  insert into public.audit_report_revisions (audit_id, revision, content, reason, approved_by)
  select a.id, max(r.revision) + 1, public.provider_report_content(a.id), btrim(p_reason), auth.uid() from public.audit_report_revisions r where r.audit_id = a.id;
end $$;

-- Aşama işleri: rapor 5 iş günü içinde baş denetçiden, onay Direktör'den, okuma sahanın direktöründen (5.8(3)).
create or replace function public.audits_provider_items()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.due_items set state = 'done' where source_table = 'provider_audits' and source_id = new.id and state = 'open';
  if new.status = 'tamamlandi' then
    update public.due_items set state = 'done' where source_table = 'audits' and source_id = new.id and state = 'open';
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('audit', format('%s denetim raporunu %s (%s)', new.number, case when old.status = 'onay_bekliyor' then 'düzeltip yeniden gönderin' else 'yazıp onaya gönderin' end, new.title),
            'provider_audits', new.id, new.lead_auditor_id, new.report_due_on);
  elsif new.status = 'onay_bekliyor' then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('audit', format('%s denetim raporunu onaylayın (%s)', new.number, new.title), 'provider_audits', new.id,
            coalesce(public.first_active_with_role('compliance_manager'), new.lead_auditor_id), public.business_day_after(public.istanbul_today(), 1));
  elsif new.status = 'raporlandi' then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    select 'action', format('Denetim raporunu okuyun: %s (%s)', new.number, new.title), 'provider_services', new.provider_service_id, r.manager_id, public.istanbul_today() + 7
      from public.audit_areas r where r.id = new.area_id;
  end if;
  return null;
end $$;
create trigger audits_provider_items after update of status on public.audits
  for each row when (new.provider_service_id is not null and new.status <> old.status) execute function public.audits_provider_items();

----------------------------------------------------------------------------
-- Statü kararı denetime dayanır; Kademe 2 eşiği; görünümler
----------------------------------------------------------------------------

create or replace function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare
  src text := pg_get_functiondef(p_fn);
begin
  if (length(src) - length(replace(src, p_old, ''))) / length(p_old) <> 1 then
    raise exception '% beklenen metni tam bir kez içermiyor: %', p_fn, p_old;
  end if;
  execute replace(src, p_old, p_new);
end $$;
do $do$
begin
  perform pg_temp.patch('public.apply_provider_status(public.provider_status_events, boolean, text[])', $$operation_decision, decided_by)$$, $$operation_decision, decided_by, audit_id)$$);
  perform pg_temp.patch('public.apply_provider_status(public.provider_status_events, boolean, text[])', $$p_event.operation_decision, auth.uid())$$, $$p_event.operation_decision, auth.uid(), p_event.audit_id)$$);
  perform pg_temp.patch('public.decide_provider_status(uuid, jsonb, jsonb)', $$e.report_no := nullif(btrim(p->>'report_no'), '');$$,
    $$e.report_no := nullif(btrim(p->>'report_no'), '');
  if nullif(p->>'audit_id', '') is not null then
    select a.id, a.method, a.performed_on, a.number into e.audit_id, e.evaluation_method, e.evaluated_on, e.report_no
      from public.audits a where a.id = (p->>'audit_id')::uuid and a.provider_service_id = s.id and a.status = 'raporlandi';
    if e.audit_id is null then
      raise exception 'Bu hizmetin onaylı denetim raporu bulunamadı' using errcode = '23514';
    end if;
  end if;$$);
  perform pg_temp.patch('public.decide_provider_status(uuid, jsonb, jsonb)', $$if e.evaluation_method is null or p_doc is null then$$, $$if e.evaluation_method is null or (p_doc is null and e.audit_id is null) then$$);
  perform pg_temp.patch('public.decide_provider_status(uuid, jsonb, jsonb)', $$-- Hizmete açan kararlarda onayın$$,
    $$if (target = 'onayli' or (target = 'kosullu' and s.status is distinct from 'onayli'))
     and exists (select 1 from public.findings f where f.provider_service_id = s.id and f.level = 'seviye_1' and f.status <> 'kapandi') then
    raise exception 'Açık Seviye 1 bulgu kapanmadan hizmete açılmaz (P-QM-013 5.9(5))' using errcode = '23514';
  end if;
  -- Hizmete açan kararlarda onayın$$);
end $do$;

-- Son 12 ayda 4 uçuşa ulaşan Kademe 3 istasyon elle bildirilir; Direktör'e değerlendirme işi açılır (P-QM-013 5.4).
create or replace function public.report_station_traffic(p_service uuid, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services := public.provider_service_for_edit(p_service, false);
begin
  if s.tier <> 3 or nullif(btrim(p_note), '') is null then
    raise exception 'Yalnız Kademe 3 istasyon için, uçuş sayısını ve dönemini yazarak bildirin' using errcode = '23514';
  end if;
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'provider_decision', format('Kademe 2 değerlendirmesi: %s, %s. %s', p.name, s.station, btrim(p_note)), 'provider_services', s.id,
         coalesce(public.first_active_with_role('compliance_manager'), auth.uid()), public.istanbul_today() + 7 from public.service_providers p where p.id = s.provider_id;
end $$;

-- Boş F-QM-012: Direktör güncel revizyonu yükler; form metni herkese açık depoda durmaz. Tek dosya vardır, yenisi üzerine yazılır.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('provider-forms', 'provider-forms', false, 20971520, array['application/pdf', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do nothing;
create policy provider_forms_select on storage.objects for select to authenticated
  using (bucket_id = 'provider-forms' and public.is_aal2() and public.is_active_user());
create policy provider_forms_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'provider-forms' and name = 'F-QM-012' and public.has_role('compliance_manager'));
create policy provider_forms_update on storage.objects for update to authenticated
  using (bucket_id = 'provider-forms' and public.has_role('compliance_manager')) with check (bucket_id = 'provider-forms' and name = 'F-QM-012' and public.has_role('compliance_manager'));

-- a.* yeni kolonları da alsın diye görünüm yeniden kurulur; tanımın kalanı 20261220000003 ile aynıdır.
drop view public.audits_status;
create view public.audits_status with (security_invoker = true) as
select a.*, s.code as area_code, s.name as area_name, p.full_name as lead_auditor_name, g.title as program_title,
  (a.status = 'planlandi' and a.planned_date < public.istanbul_today()) as overdue,
  (select count(*) from public.audit_checklist_items i where i.audit_id = a.id) as question_count,
  (select count(*) from public.audit_checklist_items i where i.audit_id = a.id and i.result is not null) as answered_count,
  (select count(*) from public.findings f where f.audit_id = a.id) as finding_count
from public.audits a
join public.audit_areas s on s.id = a.area_id
join public.profiles p on p.id = a.lead_auditor_id
left join public.audit_programs g on g.id = a.program_id;
revoke all on public.audits_status from anon;
revoke insert, update, delete, truncate on public.audits_status from authenticated;
grant select on public.audits_status to authenticated;

-- Son değerlendirme ve sonraki tarih artık denetimlerden gelir; elle girilen eski değerlendirmeler de sayılır.
create or replace view public.provider_register with (security_invoker = true) as
select s.id, s.provider_id, p.name, p.country, p.city, s.station, s.service_type, s.scope, a.code as area_code, a.manager_id, m.full_name as manager_name,
  s.approval_state, s.tier, s.status, s.status_on, s.last_event_id, s.temporary_measure, s.waived_blocks,
  s.contract_no, s.contract_date, s.internal_approval_no, s.contract_ends_on, s.contract_needs_authority, s.contract_authority_approved_on,
  s.service_started_on, s.note,
  public.provider_service_blocks(s.id) as blocks,
  public.provider_service_listed(s.id) as listed,
  ev.note as status_note, ev.article as status_article, ev.follow_up_on, ev.decided_as,
  -- Sorumlu müdürün kararını bekleyen, operasyona etkisi olan Direktör kararı.
  coalesce(ev.decided_as = 'direktor' and ev.operation_impact, false) as awaits_operation_decision,
  le.evaluated_on as last_evaluated_on, le.evaluation_method as last_evaluation_method, le.report_no as last_report_no,
  public.provider_audit_due(s.id) as next_evaluation_on,
  coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'authority', x.authority, 'number', x.number, 'scope', x.scope,
                                                'valid_until', x.valid_until, 'required', x.required) order by x.authority, x.name)
     from public.provider_approvals x where x.service_id = s.id and not exists (select 1 from public.provider_approvals n where n.replaces_id = x.id)), '[]') as approvals,
  (select r.title || ', ' || r.organisation || ', ' || to_char(r.report_date, 'DD.MM.YYYY') from public.provider_reports r
    where r.service_id = s.id and r.authority_objected_on is null order by r.report_date desc limit 1) as report_relied_on,
  coalesce((select array_agg(f.number order by f.number) from public.findings f
     where f.provider_service_id = s.id and f.status <> 'kapandi' and f.level <> 'gozlem'), '{}') as open_findings,
  na.id as next_audit_id, na.number as next_audit_number, na.planned_date as next_audit_on, (s.interval_audit_id is not null) as interval_extended
from public.provider_services s
join public.service_providers p on p.id = s.provider_id
join public.audit_areas a on a.id = s.area_id
join public.profiles m on m.id = a.manager_id
left join public.provider_status_events ev on ev.id = s.last_event_id
left join lateral (select x.evaluated_on, x.evaluation_method, x.report_no from (
    select d.performed_on as evaluated_on, d.method as evaluation_method, d.number as report_no, d.reported_at as recorded_at
      from public.audits d where d.provider_service_id = s.id and d.status = 'raporlandi'
    union all
    select e.evaluated_on, e.evaluation_method, e.report_no, e.created_at
      from public.provider_status_events e where e.service_id = s.id and e.evaluated_on is not null and e.audit_id is null) x
  order by x.evaluated_on desc, x.recorded_at desc limit 1) le on true
left join lateral (select n.id, n.number, n.planned_date from public.audits n
   where n.provider_service_id = s.id and n.status not in ('raporlandi', 'iptal') order by n.planned_date limit 1) na on true;

do $$
declare
  fn text;
begin
  foreach fn in array array['report_level1_now(uuid, text)', 'add_audit_observation(uuid, text, text)', 'add_audit_questionnaire(uuid, jsonb)', 'finish_provider_audit(uuid, date)',
      'provider_report(uuid, integer)', 'submit_provider_report(uuid, jsonb)', 'decide_provider_report(uuid, boolean, text)', 'revise_provider_report(uuid, jsonb, text)',
      'report_station_traffic(uuid, text)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
  foreach fn in array array['audit_items_provider_guard()', 'provider_audit_for_edit(uuid, public.audit_status)', 'check_report_data(jsonb)', 'provider_report_content(uuid)', 'audits_provider_items()'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated, service_role', fn);
  end loop;
end $$;
