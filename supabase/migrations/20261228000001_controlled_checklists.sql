-- Hizmet sağlayıcı kontrol listeleri CL-QM-018–021 (P-QM-013 5.8(2)): her revizyon ayrı kayıttır, Direktör etkinleştirene kadar kullanılmaz.

alter table public.checklist_templates
  add column document_code text,
  add column document_revision text check (document_revision ~ '^[0-9]{2}$'),
  add column effective_on date,
  add column approval_note text,
  add column approved_by uuid references public.profiles(id),
  add column approved_at timestamptz,
  add constraint checklist_templates_document check ((document_code is null) = (document_revision is null)),
  add constraint checklist_templates_approval check (document_code is null or not active or (approved_at is not null and approved_by is not null and approval_note is not null and effective_on is not null));
create unique index checklist_templates_document_revision on public.checklist_templates (document_code, document_revision);

alter table public.checklist_template_items add column section text, add column basis text;
alter table public.audit_checklist_items add column basis text;
alter table public.findings add column basis text;
alter table public.audits add column checklist_template_id uuid references public.checklist_templates(id);
-- İstemciden gelen dayanak eklerken silinir (findings_before_insert_provider); sonradan değiştirme yetkisi verilmez.
grant select (basis) on public.findings to authenticated;

-- Listenin kendisi ve maddeleri yalnız işlevlerle değişir. Çağıranın yetkisiyle çalışır; SECURITY DEFINER içinde current_user işlev sahibidir.
create or replace function public.checklist_document_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  code text;
begin
  if current_user in ('authenticated', 'anon') and (new.document_code is not null or new.approved_at is not null or (tg_op = 'UPDATE' and old.document_code is not null)) then
    raise exception 'Kontrol listesi elle değiştirilemez; yeni revizyon yüklenir' using errcode = '42501';
  end if;
  if new.active and new.document_code is null and (tg_op = 'INSERT' or not old.active or new.area_id <> old.area_id) then
    select t.document_code into code from public.checklist_templates t where t.area_id = new.area_id and t.approved_at is not null limit 1;
    if code is not null then
      raise exception 'Bu sahada % kullanılır; değişiklik yeni revizyonla yapılır', code using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
create trigger checklist_document_guard before insert or update on public.checklist_templates
  for each row execute function public.checklist_document_guard();

create or replace function public.checklist_document_items_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon') and exists (select 1 from public.checklist_templates t
      where t.document_code is not null and (t.id = new.template_id or (tg_op = 'UPDATE' and t.id = old.template_id))) then
    raise exception 'Kontrol listesi elle değiştirilemez; yeni revizyon yüklenir' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger checklist_document_items_guard before insert or update on public.checklist_template_items
  for each row execute function public.checklist_document_items_guard();

-- p: {code, revision, title, effective_on, items: [{section, basis, question}]}; madde numarası dizideki sıradır.
create or replace function public.load_checklist_document(p jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  doc text := p->>'code';
  rev text := p->>'revision';
  area uuid;
  latest text;
  tpl uuid;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Kontrol listesini Emniyet ve Uyumluluk İzleme Direktörü yükler (P-QM-013 5.8(2))' using errcode = '42501';
  end if;
  -- Aynı sahanın yükleme ve etkinleştirme işlemleri sırayla yapılır.
  select id into area from public.audit_areas
   where code = case doc when 'CL-QM-018' then 'HS-MRO' when 'CL-QM-019' then 'HS-EGT' when 'CL-QM-020' then 'HS-YER' when 'CL-QM-021' then 'HS-DSP' end for update;
  if area is null then
    raise exception '% için saha yok. Yalnız CL-QM-018–021 yüklenir; sahalar önce Sahalar ve tatiller ekranında açılır', coalesce(doc, 'Belge') using errcode = '23514';
  end if;
  if coalesce(rev, '') !~ '^[0-9]{2}$' or nullif(btrim(p->>'title'), '') is null or coalesce(jsonb_typeof(p->'items'), '') <> 'array' then
    raise exception 'Belgenin revizyonu, adı veya maddeleri eksik' using errcode = '23514';
  end if;
  if jsonb_array_length(p->'items') not between 1 and 100 or exists (select 1 from jsonb_array_elements(p->'items') x
      where nullif(btrim(x->>'section'), '') is null or nullif(btrim(x->>'basis'), '') is null or nullif(btrim(x->>'question'), '') is null) then
    raise exception 'Her maddede bölüm, dayanak ve kontrol kalemi olmalı; bir listede en çok 100 madde olur' using errcode = '23514';
  end if;
  select max(t.document_revision) into latest from public.checklist_templates t where t.document_code = doc and t.approved_at is not null;
  if rev <= latest then
    raise exception '% Rev.% yürürlüğe alınmış; değişiklik daha yüksek revizyon numarasıyla yüklenir', doc, latest using errcode = '23514';
  end if;

  -- Etkinleştirilmemiş taslak hiçbir denetimde kullanılmamıştır; yeniden yüklenince yeni kimlik alır, eski ekrandan etkinleştirilemez.
  delete from public.checklist_template_items i using public.checklist_templates t where t.id = i.template_id and t.document_code = doc and t.document_revision = rev;
  delete from public.checklist_templates t where t.document_code = doc and t.document_revision = rev;
  insert into public.checklist_templates (area_id, title, active, document_code, document_revision, effective_on)
  values (area, format('%s Rev.%s %s', doc, rev, btrim(p->>'title')), false, doc, rev, (p->>'effective_on')::date) returning id into tpl;
  insert into public.checklist_template_items (template_id, sort_order, section, basis, question)
  select tpl, x.n, btrim(x.v->>'section'), btrim(x.v->>'basis'), btrim(x.v->>'question')
    from jsonb_array_elements(p->'items') with ordinality x(v, n);
  return tpl;
end $$;

-- Birlikte seçilen belgeler tek işlemde yüklenir: biri reddedilirse hiçbiri kaydolmaz.
create or replace function public.load_checklist_documents(p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if (select count(*) <> count(distinct x->>'code') from jsonb_array_elements(p) x) then
    raise exception 'Aynı kontrol listesinden iki dosya seçildi' using errcode = '23514';
  end if;
  perform public.load_checklist_document(x) from jsonb_array_elements(p) x;
end $$;

create or replace function public.activate_checklist_document(p_template uuid, p_effective_on date, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  t public.checklist_templates;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Kontrol listesini Emniyet ve Uyumluluk İzleme Direktörü etkinleştirir (P-QM-013 5.8(2))' using errcode = '42501';
  end if;
  perform 1 from public.audit_areas a where a.id = (select x.area_id from public.checklist_templates x where x.id = p_template) for update;
  select * into t from public.checklist_templates where id = p_template and document_code is not null;
  if t.id is null then
    raise exception 'Kontrol listesi bulunamadı veya yeniden yüklendi; sayfayı yenileyin' using errcode = '23514';
  end if;
  if exists (select 1 from public.checklist_templates x where x.document_code = t.document_code and x.approved_at is not null and x.document_revision >= t.document_revision) then
    raise exception 'Bu revizyon veya daha yenisi zaten yürürlüğe alınmış' using errcode = '23514';
  end if;
  if p_effective_on is null or p_effective_on > public.istanbul_today() then
    raise exception 'Liste yürürlük tarihinden önce etkinleştirilemez' using errcode = '23514';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Yürürlük onayının nerede verildiğini yazın' using errcode = '23514';
  end if;
  update public.checklist_templates set active = false where area_id = t.area_id and active;
  update public.checklist_templates set active = true, effective_on = p_effective_on, approval_note = btrim(p_note), approved_by = auth.uid(), approved_at = now() where id = t.id;
end $$;

-- Listelerin 4. bölümü: denetçi listede olmayan soruyu dayanağıyla ekler.
create or replace function public.add_audit_question(p_audit uuid, p_question text, p_basis text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits := public.provider_audit_for_edit(p_audit, 'yurutuluyor');
  iid uuid;
begin
  if nullif(btrim(p_question), '') is null or nullif(btrim(p_basis), '') is null then
    raise exception 'Ek sorunun metnini ve dayanağını yazın' using errcode = '23514';
  end if;
  insert into public.audit_checklist_items (audit_id, sort_order, section, basis, question)
  select a.id, max(i.sort_order) + 1, 'Ek sorular', btrim(p_basis), btrim(p_question) from public.audit_checklist_items i where i.audit_id = a.id
  returning id into iid;
  return iid;
end $$;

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
  -- Baş denetçi yolu rol denetiminden geçmez; iki adımlı giriş ve etkin hesap burada aranır.
  perform pg_temp.patch('public.provider_audit_for_edit(uuid, public.audit_status)', 'if a.id is null or not (', 'if a.id is null or not public.is_aal2() or not public.is_active_user() or not (');
  perform pg_temp.patch('public.start_audit(uuid)', 'if a.id is null or not (', 'if a.id is null or not public.is_aal2() or not public.is_active_user() or not (');
  -- Dayanak bulguya yazılır: bulgunun sahibi denetimin maddesini göremese de NCR'da dayanağı görür. Tekrar, aynı hizmette aynı madde ve dayanakla aranır.
  perform pg_temp.patch('public.findings_before_insert_provider()', 'new.delivered_on := null;', 'new.delivered_on := null; new.basis := null;');
  perform pg_temp.patch('public.findings_before_insert_provider()', '  return new;
end', $$  if new.audit_id is not null then
    select i.basis into new.basis from public.audit_checklist_items i
     where i.audit_id = new.audit_id and i.finding_id is null and i.basis is not null and left(btrim(i.question), 200) = new.title order by i.sort_order limit 1;
  end if;
  if new.requirement_id is null and new.basis is not null then
    select f.id into new.repeat_of_id from public.findings f
     where f.provider_service_id = new.provider_service_id and f.audit_id is distinct from new.audit_id and f.basis = new.basis and f.title = new.title
       and f.created_at >= now() - interval '24 months'
     order by f.created_at desc limit 1;
  end if;
  return new;
end$$);
  perform pg_temp.patch('public.findings_follow_up_link()', 'new.repeat_of_id := previous;', 'new.repeat_of_id := previous; new.basis := (select f.basis from public.findings f where f.id = previous);');
  -- Denetim başlarken bölüm ve dayanak da kopyalanır; denetim hangi listeyle yapıldığını tutar.
  perform pg_temp.patch('public.start_audit(uuid)', 'q.section, q.checkpoints, q.evidence', 'coalesce(q.section, i.section) as section, i.basis, q.checkpoints, q.evidence');
  perform pg_temp.patch('public.start_audit(uuid)', 'question_id, section, checkpoints, evidence_hint)', 'question_id, section, basis, checkpoints, evidence_hint)');
  perform pg_temp.patch('public.start_audit(uuid)', 's.qid, s.section, s.checkpoints', 's.qid, s.section, s.basis, s.checkpoints');
  perform pg_temp.patch('public.start_audit(uuid)', 'started_at = now() where', 'started_at = now(), checklist_template_id = t.id where');
  -- Rapor listeyi denetimin kaydından okur; bu paketten önce başlamış denetimde eski kural sürer.
  perform pg_temp.patch('public.provider_report_content(uuid)',
    $$(select t.title from public.checklist_templates t where t.area_id = a.area_id and t.created_at <= a.started_at order by t.created_at desc limit 1)$$,
    $$coalesce((select t.title from public.checklist_templates t where t.id = a.checklist_template_id),
      (select t.title from public.checklist_templates t where t.area_id = a.area_id and t.created_at <= a.started_at order by t.created_at desc limit 1))$$);
  perform pg_temp.patch('public.provider_report_content(uuid)', $$'no', i.sort_order, 'question'$$, $$'no', i.sort_order, 'section', i.section, 'question'$$);
  perform pg_temp.patch('public.provider_report_content(uuid)', $$'ref', (select g.code || ' ' || q.ref from public.requirements q join public.regulation_revisions v on v.id = q.revision_id join public.regulations g on g.id = v.regulation_id where q.id = i.requirement_id)$$,
    $$'ref', coalesce(i.basis, (select g.code || ' ' || q.ref from public.requirements q join public.regulation_revisions v on v.id = q.revision_id join public.regulations g on g.id = v.regulation_id where q.id = i.requirement_id))$$);
end $do$;

revoke execute on function public.checklist_document_guard(), public.checklist_document_items_guard() from public, anon, authenticated, service_role;
revoke execute on function public.load_checklist_document(jsonb), public.load_checklist_documents(jsonb), public.activate_checklist_document(uuid, date, text), public.add_audit_question(uuid, text, text) from public, anon;
grant execute on function public.load_checklist_document(jsonb), public.load_checklist_documents(jsonb), public.activate_checklist_document(uuid, date, text), public.add_audit_question(uuid, text, text) to authenticated;
