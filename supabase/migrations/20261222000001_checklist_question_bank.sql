-- Kontrol formu soru bankası: sorular konu (saha kodu) altında tutulur, her soru birden fazla mevzuat maddesine
-- (farklı yetki alanlarından da) bağlanabilir. Form, bankadan seçilen sorularla ve seçilen otoritelerin
-- referanslarıyla oluşturulur; denetim başlarken soru, kontrol noktaları ve referanslar denetime kopyalanır.
-- Dayanak: SHT-UYUMLULUK İZLEME 9(10) (kontrol formu soruları mevzuat maddelerine bağlıdır).

----------------------------------------------------------------------------
-- Soru bankası
----------------------------------------------------------------------------

create table public.checklist_questions (
  id uuid primary key default gen_random_uuid(),
  key text not null unique check (key ~ '^[A-Z0-9-]+$'),
  -- Konu: genellikle saha kodu (SMS, ERP, OPS...). Form ekranı sahanın kodundaki soruları önerir.
  topic text not null check (topic ~ '^[A-Z0-9-]+$'),
  section text,
  sort_order integer not null check (sort_order > 0),
  question text not null check (btrim(question) <> ''),
  checkpoints text,
  evidence text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index checklist_questions_topic on public.checklist_questions (topic, sort_order);

-- Referans sırası: ilk etkin referans sorunun ana maddesidir (bulgu bu maddeye bağlanır).
create table public.checklist_question_refs (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null references public.checklist_questions(id),
  requirement_id uuid not null references public.requirements(id),
  sort_order integer not null check (sort_order > 0),
  -- Yetki alanına özel kontrol notu (ör. EASA'da ek şart).
  note text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (question_id, requirement_id)
);
create index checklist_question_refs_question on public.checklist_question_refs (question_id, sort_order);

----------------------------------------------------------------------------
-- Şablon ve denetim formu ekleri
----------------------------------------------------------------------------

-- Boş dizi: tüm otoritelerin referansları. Dolu: yalnız bu otorite kodlarının referansları (ör. {SHGM,UAB,HMB}).
alter table public.checklist_templates add column authority_codes text[] not null default '{}';

alter table public.checklist_template_items add column question_id uuid references public.checklist_questions(id);
create unique index checklist_template_items_question on public.checklist_template_items (template_id, question_id)
  where question_id is not null;

alter table public.audit_checklist_items
  add column question_id uuid references public.checklist_questions(id),
  add column section text,
  add column checkpoints text,
  add column evidence_hint text;

create table public.audit_checklist_item_refs (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.audit_checklist_items(id),
  requirement_id uuid not null references public.requirements(id),
  sort_order integer not null check (sort_order > 0),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (item_id, requirement_id)
);
create index audit_checklist_item_refs_item on public.audit_checklist_item_refs (item_id, sort_order);
create index audit_checklist_item_refs_requirement on public.audit_checklist_item_refs (requirement_id);

-- Mevcut denetim satırlarının tek referansı yeni tabloya taşınır.
insert into public.audit_checklist_item_refs (item_id, requirement_id, sort_order)
select id, requirement_id, 1 from public.audit_checklist_items where requirement_id is not null;

-- Referansın otorite kodu (şablon süzgeci için).
create or replace function public.requirement_authority_code(rid uuid)
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select au.code from public.requirements q
    join public.regulation_revisions rv on rv.id = q.revision_id
    join public.regulations r on r.id = rv.regulation_id
    join public.authorities au on au.id = r.authority_id
   where q.id = rid;
$$;
revoke execute on function public.requirement_authority_code(uuid) from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- Bankadan form oluşturma
----------------------------------------------------------------------------

-- Sahanın etkin formu varsa yeni form onun yerine geçer (önceki pasifleşir; yapılmış denetimler etkilenmez).
create or replace function public.create_checklist_template(p_area uuid, p_title text, p_questions uuid[], p_authorities text[])
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  tpl uuid;
  codes text[] := coalesce(p_authorities, '{}');
  bad text;
  n integer;
begin
  if not public.is_cm_editor() then
    raise exception 'Kontrol formunu uyum yöneticisi oluşturur' using errcode = '42501';
  end if;
  if not exists (select 1 from public.audit_areas where id = p_area and active) then
    raise exception 'Saha bulunamadı' using errcode = '23514';
  end if;
  if nullif(btrim(p_title), '') is null then
    raise exception 'Form adı zorunludur' using errcode = '23514';
  end if;
  if coalesce(cardinality(p_questions), 0) = 0 then
    raise exception 'En az bir soru seçin' using errcode = '23514';
  end if;
  select string_agg(c, ', ') into bad from unnest(codes) c where not exists (select 1 from public.authorities au where au.code = c);
  if bad is not null then
    raise exception 'Bilinmeyen otorite: %', bad using errcode = '23514';
  end if;
  select count(*) into n from public.checklist_questions where id = any(p_questions) and active;
  if n <> (select count(distinct x) from unnest(p_questions) x) then
    raise exception 'Seçilen soruların bazıları bankada yok veya pasif' using errcode = '23514';
  end if;

  update public.checklist_templates set active = false where area_id = p_area and active;
  insert into public.checklist_templates (area_id, title, authority_codes)
  values (p_area, btrim(p_title), codes) returning id into tpl;

  insert into public.checklist_template_items (template_id, sort_order, question_id, question, requirement_id)
  select tpl, row_number() over (order by q.topic, q.sort_order, q.key), q.id, q.question,
    (select r.requirement_id from public.checklist_question_refs r
      where r.question_id = q.id and r.active
        and (cardinality(codes) = 0 or public.requirement_authority_code(r.requirement_id) = any(codes))
      order by r.sort_order limit 1)
  from public.checklist_questions q
  where q.id = any(p_questions);
  return tpl;
end $$;
revoke execute on function public.create_checklist_template(uuid, text, uuid[], text[]) from public, anon, service_role;
grant execute on function public.create_checklist_template(uuid, text, uuid[], text[]) to authenticated;

----------------------------------------------------------------------------
-- Denetim başlarken: bankadaki güncel soru, kontrol noktaları ve şablonun otoritelerine ait referanslar kopyalanır.
----------------------------------------------------------------------------

create or replace function public.start_audit(p_audit uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
  t public.checklist_templates;
begin
  select * into a from public.audits where id = p_audit for update;
  if a.id is null or not (a.lead_auditor_id = auth.uid() or public.is_cm_editor()) then
    raise exception 'Denetimi baş denetçi veya uyum yöneticisi başlatır' using errcode = '42501';
  end if;
  if a.status <> 'planlandi' then
    raise exception 'Yalnız planlanmış denetim başlatılır' using errcode = '23514';
  end if;
  if a.program_id is not null and not exists (select 1 from public.audit_programs p where p.id = a.program_id and p.status = 'onayli') then
    raise exception 'Programı onaylanmamış denetim başlatılamaz' using errcode = '23514';
  end if;
  select * into t from public.checklist_templates where area_id = a.area_id and active;
  if t.id is null then
    raise exception 'Bu saha için etkin kontrol formu yok' using errcode = '23514';
  end if;

  with src as (
    select i.sort_order, i.requirement_id, i.question, q.id as qid, q.question as bank_question,
           q.section, q.checkpoints, q.evidence
      from public.checklist_template_items i
      left join public.checklist_questions q on q.id = i.question_id
     where i.template_id = t.id and i.active and (i.question_id is null or q.active)
  ),
  refs as (
    select r.question_id, r.requirement_id, r.sort_order, r.note
      from public.checklist_question_refs r
     where r.active and r.question_id in (select qid from src where qid is not null)
       and (cardinality(t.authority_codes) = 0 or public.requirement_authority_code(r.requirement_id) = any(t.authority_codes))
  )
  insert into public.audit_checklist_items (audit_id, sort_order, requirement_id, question, question_id, section, checkpoints, evidence_hint)
  select a.id, row_number() over (order by s.sort_order),
    case when s.qid is null then s.requirement_id
         else (select x.requirement_id from refs x where x.question_id = s.qid order by x.sort_order limit 1) end,
    coalesce(s.bank_question, s.question), s.qid, s.section, s.checkpoints, s.evidence
  from src s;
  if not found then
    raise exception 'Kontrol formunda soru yok' using errcode = '23514';
  end if;

  insert into public.audit_checklist_item_refs (item_id, requirement_id, sort_order, note)
  select ai.id, r.requirement_id, row_number() over (partition by ai.id order by r.sort_order), r.note
    from public.audit_checklist_items ai
    join public.checklist_question_refs r on r.question_id = ai.question_id and r.active
   where ai.audit_id = a.id
     and (cardinality(t.authority_codes) = 0 or public.requirement_authority_code(r.requirement_id) = any(t.authority_codes));
  insert into public.audit_checklist_item_refs (item_id, requirement_id, sort_order)
  select ai.id, ai.requirement_id, 1 from public.audit_checklist_items ai
   where ai.audit_id = a.id and ai.question_id is null and ai.requirement_id is not null;

  update public.audits set status = 'yurutuluyor', started_at = now() where id = a.id;
end $$;
revoke execute on function public.start_audit(uuid) from public, anon, service_role;
grant execute on function public.start_audit(uuid) to authenticated;

----------------------------------------------------------------------------
-- Yetkiler ve RLS
----------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array['checklist_questions', 'checklist_question_refs', 'audit_checklist_item_refs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke delete, truncate on public.%I from authenticated', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2())', t || '_aal2', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user())', t || '_active', t);
    perform public.enable_server_timestamps(format('public.%I', t)::regclass);
    perform public.enable_audit(format('public.%I', t)::regclass);
  end loop;
  -- Banka: herkes okur, uyum yöneticisi yazar.
  foreach t in array array['checklist_questions', 'checklist_question_refs'] loop
    execute format('create policy %I on public.%I for select to authenticated using (true)', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (public.is_cm_editor())', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (public.is_cm_editor()) with check (public.is_cm_editor())', t || '_update', t);
  end loop;
end $$;

-- Banka referansının maddesi ve sorusu sonradan değiştirilemez (yanlış referans pasifleştirilip yenisi eklenir).
revoke update on public.checklist_question_refs from authenticated;
grant update (note, active, sort_order) on public.checklist_question_refs to authenticated;
-- Soru anahtarı ve konusu sabittir.
revoke update on public.checklist_questions from authenticated;
grant update (section, sort_order, question, checkpoints, evidence, active) on public.checklist_questions to authenticated;

-- Denetim referansları yalnız start_audit ile oluşur; denetimi görebilen okur.
create policy audit_checklist_item_refs_select on public.audit_checklist_item_refs for select to authenticated
  using (exists (select 1 from public.audit_checklist_items i where i.id = item_id and public.can_see_audit(i.audit_id)));
revoke insert, update on public.audit_checklist_item_refs from authenticated;

-- Denetim satırının yeni kolonları kullanıcıya kapalı (yalnız yanıt kolonları güncellenir; mevcut grant korunur).

----------------------------------------------------------------------------
-- Banka görünümü: referansların mevzuat kodu, otoritesi ve revizyon durumu
-- (eski revizyona bağlı referans "gözden geçir" olarak işaretlenir).
----------------------------------------------------------------------------

create view public.checklist_question_refs_status with (security_invoker = true) as
select r.id, r.question_id, r.requirement_id, r.sort_order, r.note, r.active,
  au.code as authority_code, g.code as regulation_code, q.ref, q.heading, rv.label as revision_label,
  rv.status as revision_status, (rv.status = 'superseded') as needs_review
from public.checklist_question_refs r
join public.requirements q on q.id = r.requirement_id
join public.regulation_revisions rv on rv.id = q.revision_id
join public.regulations g on g.id = rv.regulation_id
join public.authorities au on au.id = g.authority_id;
revoke all on public.checklist_question_refs_status from anon;
grant select on public.checklist_question_refs_status to authenticated;

----------------------------------------------------------------------------
-- Uyum matrisi: bir soru birden fazla maddeyi kontrol eder; madde özeti tüm referanslardan sayılır.
----------------------------------------------------------------------------

create or replace view public.requirement_cm_status with (security_invoker = true) as
with req as (
  select q.id, r.code as regulation_code, q.ref
  from public.requirements q
  join public.regulation_revisions rv on rv.id = q.revision_id
  join public.regulations r on r.id = rv.regulation_id
),
checks as (
  select req.regulation_code, req.ref,
    count(*) as checked_count,
    max((a.reported_at at time zone 'Europe/Istanbul')::date) as last_checked_on,
    count(*) filter (where i.result in ('uygunsuz', 'gozlem')) as nonconform_count
  from public.audit_checklist_item_refs x
  join public.audit_checklist_items i on i.id = x.item_id
  join public.audits a on a.id = i.audit_id and a.status = 'raporlandi'
  join req on req.id = x.requirement_id
  group by req.regulation_code, req.ref
),
fnd as (
  select req.regulation_code, req.ref,
    count(*) as finding_count,
    count(*) filter (where f.status <> 'kapandi') as open_finding_count,
    count(*) filter (where f.status <> 'kapandi' and f.due_date < public.istanbul_today()) as overdue_finding_count
  from public.findings f
  join req on req.id = f.requirement_id
  group by req.regulation_code, req.ref
)
select coalesce(c.regulation_code, f.regulation_code) as regulation_code,
  coalesce(c.ref, f.ref) as ref,
  coalesce(c.checked_count, 0) as checked_count,
  c.last_checked_on,
  coalesce(c.nonconform_count, 0) as nonconform_count,
  coalesce(f.finding_count, 0) as finding_count,
  coalesce(f.open_finding_count, 0) as open_finding_count,
  coalesce(f.overdue_finding_count, 0) as overdue_finding_count
from checks c
full join fnd f on f.regulation_code = c.regulation_code and f.ref = c.ref;
