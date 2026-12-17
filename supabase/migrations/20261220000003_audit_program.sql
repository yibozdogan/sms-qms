-- Compliance Monitoring, PR 2: uyumluluk izleme programı, denetimler ve kontrol formları.
-- Dayanak: SHT-UYUMLULUK İZLEME 9(2)-(5), 9(7), 9(8), 9(10), 9(13).

create type public.audit_type as enum ('planli', 'plansiz', 'takip', 'tedarikci');
create type public.audit_status as enum ('planlandi', 'yurutuluyor', 'raporlandi', 'iptal');
create type public.program_status as enum ('taslak', 'onayli');
create type public.checklist_result as enum ('uygun', 'uygunsuz', 'uygulanmaz', 'gozlem');

----------------------------------------------------------------------------
-- Denetçi yetkileri (9(8)): denetçi yalnız yetkili olduğu sahada atanır
----------------------------------------------------------------------------

create table public.auditor_authorizations (
  id uuid primary key default gen_random_uuid(),
  auditor_id uuid not null references public.profiles(id),
  area_id uuid not null references public.audit_areas(id),
  note text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (auditor_id, area_id)
);

----------------------------------------------------------------------------
-- Program (9(2)): en az 12 aylık dönem, sorumlu müdür onayı
----------------------------------------------------------------------------

create table public.audit_programs (
  id uuid primary key default gen_random_uuid(),
  title text not null check (btrim(title) <> ''),
  period_start date not null,
  period_end date not null,
  status public.program_status not null default 'taslak',
  approved_by uuid references public.profiles(id),
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (period_end >= (period_start + interval '1 year' - interval '1 day')::date),
  check (period_end <= (period_start + interval '2 years')::date),
  check (status = 'taslak' or (approved_by is not null and approved_at is not null))
);

----------------------------------------------------------------------------
-- Denetimler
----------------------------------------------------------------------------

create table public.audits (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  program_id uuid references public.audit_programs(id),
  area_id uuid not null references public.audit_areas(id),
  type public.audit_type not null,
  title text not null check (btrim(title) <> ''),
  planned_date date not null,
  original_planned_date date,
  reschedule_reason text,
  lead_auditor_id uuid not null references public.profiles(id),
  status public.audit_status not null default 'planlandi',
  started_at timestamptz,
  reported_at timestamptz,
  report_summary text,
  cancel_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (type <> 'planli' or program_id is not null),
  check (status <> 'raporlandi' or (reported_at is not null and nullif(btrim(report_summary), '') is not null)),
  check (status <> 'iptal' or nullif(btrim(cancel_reason), '') is not null)
);
create index audits_area on public.audits (area_id, status);

alter table public.findings add column audit_id uuid references public.audits(id);
create index findings_audit on public.findings (audit_id);

----------------------------------------------------------------------------
-- Kontrol formları (9(10)): sorular mevzuat maddelerine bağlı
----------------------------------------------------------------------------

create table public.checklist_templates (
  id uuid primary key default gen_random_uuid(),
  area_id uuid not null references public.audit_areas(id),
  title text not null check (btrim(title) <> ''),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index checklist_templates_one_active on public.checklist_templates (area_id) where active;

create table public.checklist_template_items (
  id uuid primary key default gen_random_uuid(),
  template_id uuid not null references public.checklist_templates(id),
  sort_order integer not null check (sort_order > 0),
  requirement_id uuid references public.requirements(id),
  question text not null check (btrim(question) <> ''),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (template_id, sort_order)
);

-- Denetim başlarken şablondan kopyalanır: şablon sonradan değişse de yapılan denetimin formu değişmez.
create table public.audit_checklist_items (
  id uuid primary key default gen_random_uuid(),
  audit_id uuid not null references public.audits(id),
  sort_order integer not null,
  requirement_id uuid references public.requirements(id),
  question text not null,
  result public.checklist_result,
  evidence_note text,
  finding_id uuid references public.findings(id),
  answered_by uuid references public.profiles(id),
  answered_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (audit_id, sort_order)
);

----------------------------------------------------------------------------
-- Yardımcılar
----------------------------------------------------------------------------

create or replace function public.is_lead_auditor(aid uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.audits a where a.id = aid and a.lead_auditor_id = auth.uid());
$$;
revoke execute on function public.is_lead_auditor(uuid) from public, anon;
grant execute on function public.is_lead_auditor(uuid) to authenticated, service_role;

-- Yöneticiler tüm denetimleri, baş denetçi ve saha sorumlusu kendi denetimlerini görür.
create or replace function public.can_see_audit(aid uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_manager() or exists (
    select 1 from public.audits a join public.audit_areas s on s.id = a.area_id
     where a.id = aid and auth.uid() in (a.lead_auditor_id, s.manager_id)
  );
$$;
revoke execute on function public.can_see_audit(uuid) from public, anon;
grant execute on function public.can_see_audit(uuid) to authenticated, service_role;

----------------------------------------------------------------------------
-- Denetim tetikleyicileri
----------------------------------------------------------------------------

-- current_user denetlendiği için SECURITY INVOKER: RPC'lerden (definer) gelen geçişler kullanıcı kuralına takılmaz.
create or replace function public.audits_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  yr text := to_char(now() at time zone 'Europe/Istanbul', 'YYYY');
  seq integer;
  area public.audit_areas;
  prog public.audit_programs;
begin
  select * into area from public.audit_areas where id = new.area_id;

  if tg_op = 'INSERT' then
    perform pg_advisory_xact_lock(hashtext('audits_number_' || yr));
    select coalesce(max(split_part(number, '-', 3)::int), 0) + 1 into seq
      from public.audits where number like 'DNT-' || yr || '-%';
    new.number := format('DNT-%s-%s', yr, lpad(seq::text, 3, '0'));
    new.status := 'planlandi';
    new.original_planned_date := new.planned_date;
    new.reschedule_reason := null;
    new.started_at := null; new.reported_at := null; new.report_summary := null; new.cancel_reason := null;
    if new.planned_date < public.istanbul_today() then
      raise exception 'Denetim geçmiş tarihe planlanamaz' using errcode = '23514';
    end if;
  else
    if new.number is distinct from old.number or new.original_planned_date is distinct from old.original_planned_date
       or new.program_id is distinct from old.program_id or new.area_id is distinct from old.area_id or new.type is distinct from old.type then
      raise exception 'Denetimin numarası, programı, sahası ve türü değiştirilemez' using errcode = '42501';
    end if;
    if old.status in ('raporlandi', 'iptal') and current_user in ('authenticated', 'anon') then
      raise exception 'Raporlanmış veya iptal edilmiş denetim değiştirilemez' using errcode = '42501';
    end if;
    -- 9(4): yapılamayan denetim en geç 3 ay içinde yeniden planlanır; gerekçe zorunlu.
    if new.planned_date is distinct from old.planned_date then
      if old.status <> 'planlandi' then
        raise exception 'Yalnız planlanmış denetimin tarihi değişir' using errcode = '23514';
      end if;
      if new.planned_date > (old.original_planned_date + interval '3 months')::date then
        raise exception 'Denetim ilk planlanan tarihten en çok 3 ay sonraya ertelenebilir (en geç %)',
          to_char((old.original_planned_date + interval '3 months')::date, 'DD.MM.YYYY') using errcode = '23514';
      end if;
      if new.planned_date < public.istanbul_today() then
        raise exception 'Denetim geçmiş tarihe planlanamaz' using errcode = '23514';
      end if;
      if nullif(btrim(new.reschedule_reason), '') is null or new.reschedule_reason is not distinct from old.reschedule_reason then
        raise exception 'Tarih değişikliği için gerekçe yazın' using errcode = '23514';
      end if;
    end if;
  end if;

  -- 9(7), 9(8): denetçi yetkili olmalı ve kendi idari sorumluluğundaki sahayı denetleyemez.
  if tg_op = 'INSERT' or new.lead_auditor_id is distinct from old.lead_auditor_id then
    if new.lead_auditor_id = area.manager_id then
      raise exception 'Denetçi kendi idari sorumluluğundaki sahayı denetleyemez (SHT-UYUMLULUK İZLEME 9(7))' using errcode = '23514';
    end if;
    if not exists (select 1 from public.auditor_authorizations z
                    where z.auditor_id = new.lead_auditor_id and z.area_id = new.area_id and z.active) then
      raise exception 'Baş denetçinin bu sahada denetçi yetkisi yok (SHT-UYUMLULUK İZLEME 9(8))' using errcode = '23514';
    end if;
  end if;

  if new.program_id is not null then
    select * into prog from public.audit_programs where id = new.program_id;
    if tg_op = 'INSERT' and (new.planned_date < prog.period_start or new.planned_date > prog.period_end) then
      raise exception 'Planlanan tarih program dönemi içinde olmalı' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
create trigger audits_guard before insert or update on public.audits
  for each row execute function public.audits_guard();
revoke execute on function public.audits_guard() from public, anon, authenticated, service_role;

-- Baş denetçiye vadeli iş: tarih/denetçi değişince eşitlenir, raporlanınca tamamlanır, iptalde kapanır.
create or replace function public.audits_sync_due_item()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  item_title text := format('%s denetimi: %s', new.number, new.title);
begin
  if tg_op = 'INSERT' then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('audit', item_title, 'audits', new.id, new.lead_auditor_id, new.planned_date);
    return null;
  end if;
  if new.status = 'raporlandi' then
    update public.due_items set state = 'done' where source_table = 'audits' and source_id = new.id and state = 'open';
  elsif new.status = 'iptal' then
    update public.due_items set state = 'cancelled' where source_table = 'audits' and source_id = new.id and state = 'open';
  else
    update public.due_items set due_date = new.planned_date, owner_id = new.lead_auditor_id, title = item_title
     where source_table = 'audits' and source_id = new.id and state = 'open'
       and (due_date, owner_id, title) is distinct from (new.planned_date, new.lead_auditor_id, item_title);
  end if;
  return null;
end $$;
create trigger audits_sync_due_item after insert or update on public.audits
  for each row execute function public.audits_sync_due_item();
revoke execute on function public.audits_sync_due_item() from public, anon, authenticated, service_role;

-- Bulgu ve denetim işleri yalnız kendi ekranlarından kapanır (PR 1 korumasının genişletilmiş hali).
create or replace function public.due_items_finding_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if old.source_table in ('findings', 'audits') and current_user in ('authenticated', 'anon')
     and (new.state, new.due_date, new.owner_id) is distinct from (old.state, old.due_date, old.owner_id) then
    raise exception 'Bulgu ve denetim işleri kendi ekranlarından yönetilir' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public.audit_programs_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    new.status := 'taslak'; new.approved_by := null; new.approved_at := null;
    return new;
  end if;
  if old.status = 'onayli' and current_user in ('authenticated', 'anon')
     and (new.title, new.period_start, new.period_end, new.status) is distinct from (old.title, old.period_start, old.period_end, old.status) then
    raise exception 'Onaylı programın dönemi değiştirilemez; değişiklikler denetimler üzerinden yapılır' using errcode = '42501';
  end if;
  if new.period_start is distinct from old.period_start
     and exists (select 1 from public.audits a where a.program_id = old.id and a.original_planned_date < new.period_start) then
    raise exception 'Programdaki denetimler yeni dönemin dışında kalıyor' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger audit_programs_guard before insert or update on public.audit_programs
  for each row execute function public.audit_programs_guard();
revoke execute on function public.audit_programs_guard() from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- Durum geçişleri (RPC)
----------------------------------------------------------------------------

-- 9(2): program sorumlu müdür bilgisi dahilinde onaylanır. Onayla birlikte dönemin her çeyrek sonu için
-- SHGM'ye plan revizyonu bildirimi işi açılır (9(4)).
create or replace function public.approve_audit_program(p_program uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  p public.audit_programs;
  q date;
  owner uuid;
begin
  if not public.has_role('accountable_manager') then
    raise exception 'Programı sorumlu müdür onaylar' using errcode = '42501';
  end if;
  select * into p from public.audit_programs where id = p_program for update;
  if p.id is null or p.status <> 'taslak' then
    raise exception 'Onay bekleyen taslak program yok' using errcode = '23514';
  end if;
  if not exists (select 1 from public.audits a where a.program_id = p.id and a.status <> 'iptal') then
    raise exception 'Denetim içermeyen program onaylanamaz' using errcode = '23514';
  end if;
  update public.audit_programs set status = 'onayli', approved_by = auth.uid(), approved_at = now() where id = p.id;

  select ur.user_id into owner from public.user_roles ur join public.profiles pr on pr.id = ur.user_id
   where pr.active and ur.role = 'compliance_manager' order by pr.created_at limit 1;
  owner := coalesce(owner, auth.uid());
  q := (date_trunc('quarter', p.period_start) + interval '3 months' - interval '1 day')::date;
  loop
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('authority_report',
            format('%s: %s denetim planı revizyonlarını SHGM''ye bildir (SHT-UYUMLULUK İZLEME 9(4))', p.title, to_char(q, 'YYYY "Ç"Q')),
            'audit_programs', p.id, owner, greatest(q, public.istanbul_today()));
    exit when q >= p.period_end;
    q := (date_trunc('quarter', q + 1) + interval '3 months' - interval '1 day')::date;
  end loop;
end $$;

-- Denetim başlar: alanın etkin şablonu forma kopyalanır.
create or replace function public.start_audit(p_audit uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
  tpl uuid;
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
  select id into tpl from public.checklist_templates where area_id = a.area_id and active;
  if tpl is null then
    raise exception 'Bu saha için etkin kontrol formu yok' using errcode = '23514';
  end if;
  insert into public.audit_checklist_items (audit_id, sort_order, requirement_id, question)
  select a.id, row_number() over (order by i.sort_order), i.requirement_id, i.question
    from public.checklist_template_items i where i.template_id = tpl and i.active;
  if not found then
    raise exception 'Kontrol formunda soru yok' using errcode = '23514';
  end if;
  update public.audits set status = 'yurutuluyor', started_at = now() where id = a.id;
end $$;

-- Rapor: tüm sorular yanıtlanmış ve her uygunsuzluk bir bulguya bağlanmış olmalı.
create or replace function public.report_audit(p_audit uuid, p_summary text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
  open_q integer;
  unlinked integer;
begin
  select * into a from public.audits where id = p_audit for update;
  if a.id is null or not (a.lead_auditor_id = auth.uid() or public.is_cm_editor()) then
    raise exception 'Denetimi baş denetçi veya uyum yöneticisi raporlar' using errcode = '42501';
  end if;
  if a.status <> 'yurutuluyor' then
    raise exception 'Yalnız yürütülen denetim raporlanır' using errcode = '23514';
  end if;
  if nullif(btrim(p_summary), '') is null then
    raise exception 'Rapor özeti zorunludur' using errcode = '23514';
  end if;
  select count(*) filter (where result is null),
         count(*) filter (where result in ('uygunsuz', 'gozlem') and finding_id is null)
    into open_q, unlinked from public.audit_checklist_items where audit_id = a.id;
  if open_q > 0 then
    raise exception 'Yanıtlanmamış % soru var', open_q using errcode = '23514';
  end if;
  if unlinked > 0 then
    raise exception 'Bulguya bağlanmamış % uygunsuzluk/gözlem var', unlinked using errcode = '23514';
  end if;
  update public.audits set status = 'raporlandi', reported_at = now(), report_summary = btrim(p_summary) where id = a.id;
end $$;

create or replace function public.cancel_audit(p_audit uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.is_cm_editor() then
    raise exception 'Denetimi uyum yöneticisi iptal eder' using errcode = '42501';
  end if;
  if nullif(btrim(p_reason), '') is null then
    raise exception 'İptal gerekçesi zorunludur (ör. tedarikçi sözleşmesi bitti, süreç kaldırıldı, mücbir sebep)' using errcode = '23514';
  end if;
  update public.audits set status = 'iptal', cancel_reason = btrim(p_reason)
   where id = p_audit and status = 'planlandi';
  if not found then
    raise exception 'Yalnız planlanmış denetim iptal edilir' using errcode = '23514';
  end if;
end $$;

do $$
declare
  fn text;
begin
  foreach fn in array array['approve_audit_program(uuid)', 'start_audit(uuid)', 'report_audit(uuid, text)', 'cancel_audit(uuid, text)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
end $$;

-- Form satırı: yalnız yürütülen denetimde, yalnız yanıt kolonları; yanıtlayan ve zaman sunucudan.
create or replace function public.audit_checklist_items_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if not exists (select 1 from public.audits a where a.id = old.audit_id and a.status = 'yurutuluyor') then
    raise exception 'Form yalnız yürütülen denetimde doldurulur' using errcode = '42501';
  end if;
  if new.finding_id is not null and new.finding_id is distinct from old.finding_id
     and not exists (select 1 from public.findings f where f.id = new.finding_id and f.audit_id = old.audit_id) then
    raise exception 'Satır yalnız bu denetimin bulgusuna bağlanır' using errcode = '23514';
  end if;
  if (new.result, new.evidence_note) is distinct from (old.result, old.evidence_note) then
    new.answered_by := auth.uid();
    new.answered_at := now();
  end if;
  return new;
end $$;
create trigger audit_checklist_items_guard before update on public.audit_checklist_items
  for each row execute function public.audit_checklist_items_guard();
revoke execute on function public.audit_checklist_items_guard() from public, anon, authenticated, service_role;

-- Denetim bulgusu yalnız yürütülen denetimde açılır.
create or replace function public.findings_audit_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.audit_id is not null then
    if new.source <> 'denetim' then
      raise exception 'Denetime bağlı bulgunun kaynağı iç denetim olmalı' using errcode = '23514';
    end if;
    if not exists (select 1 from public.audits a where a.id = new.audit_id and a.status = 'yurutuluyor' and a.area_id = new.area_id) then
      raise exception 'Bulgu yalnız yürütülen denetimde ve denetimin sahasında açılır' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
create trigger findings_audit_guard before insert on public.findings
  for each row execute function public.findings_audit_guard();
revoke execute on function public.findings_audit_guard() from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- Yetkiler ve RLS
----------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array['auditor_authorizations', 'audit_programs', 'audits', 'checklist_templates',
                           'checklist_template_items', 'audit_checklist_items'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke delete, truncate on public.%I from authenticated', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2())', t || '_aal2', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user())', t || '_active', t);
    perform public.enable_server_timestamps(format('public.%I', t)::regclass);
    perform public.enable_audit(format('public.%I', t)::regclass);
  end loop;
end $$;

-- Denetçi yetkileri, programlar ve şablonlar: herkes okur, uyum yöneticisi yazar.
do $$
declare
  t text;
begin
  foreach t in array array['auditor_authorizations', 'audit_programs', 'checklist_templates', 'checklist_template_items'] loop
    execute format('create policy %I on public.%I for select to authenticated using (true)', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (public.is_cm_editor())', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (public.is_cm_editor()) with check (public.is_cm_editor())', t || '_update', t);
  end loop;
end $$;
revoke update on public.audit_programs from authenticated;
grant update (title, period_start, period_end) on public.audit_programs to authenticated;
revoke insert on public.audit_programs from authenticated;
grant insert (id, title, period_start, period_end) on public.audit_programs to authenticated;

-- Denetimler: uyum yöneticisi planlar; durum yalnız RPC ile.
create policy audits_select on public.audits for select to authenticated using (public.can_see_audit(id));
create policy audits_insert on public.audits for insert to authenticated with check (public.is_cm_editor());
create policy audits_update on public.audits for update to authenticated
  using (public.is_cm_editor()) with check (public.is_cm_editor());
revoke insert, update on public.audits from authenticated;
grant insert (id, program_id, area_id, type, title, planned_date, lead_auditor_id) on public.audits to authenticated;
grant update (title, planned_date, reschedule_reason, lead_auditor_id) on public.audits to authenticated;

-- Form satırları: denetimi görebilen okur; baş denetçi ve uyum yöneticisi yanıtlar. Satırlar start_audit ile oluşur.
create policy audit_checklist_items_select on public.audit_checklist_items for select to authenticated
  using (public.can_see_audit(audit_id));
create policy audit_checklist_items_update on public.audit_checklist_items for update to authenticated
  using (public.is_lead_auditor(audit_id) or public.is_cm_editor())
  with check (public.is_lead_auditor(audit_id) or public.is_cm_editor());
revoke insert, update on public.audit_checklist_items from authenticated;
grant update (result, evidence_note, finding_id) on public.audit_checklist_items to authenticated;

-- Bulgu: yöneticiler veya yürütülen denetimin baş denetçisi (yalnız o denetime) açar.
drop policy findings_insert on public.findings;
create policy findings_insert on public.findings for insert to authenticated
  with check (public.is_manager() or (audit_id is not null and public.is_lead_auditor(audit_id)));
grant insert (audit_id) on public.findings to authenticated;
-- Denetim bulgusunu baş denetçi de görür.
drop policy findings_select on public.findings;
create policy findings_select on public.findings for select to authenticated
  using (public.can_see_finding(id) or (audit_id is not null and public.is_lead_auditor(audit_id)));

----------------------------------------------------------------------------
-- Saha durumu (9(5)): son raporlanan denetim, sonraki plan ve 24 ay sınırı
----------------------------------------------------------------------------

create view public.audit_area_status with (security_invoker = true) as
select s.id, s.code, s.name, s.manager_id, s.max_interval_months, s.active,
  last.reported_on as last_audit_on,
  nxt.planned_date as next_planned_on,
  (last.reported_on + make_interval(months => s.max_interval_months))::date as due_by,
  case
    when last.reported_on is null then 'never'
    when (last.reported_on + make_interval(months => s.max_interval_months))::date < public.istanbul_today() then 'overdue'
    when (last.reported_on + make_interval(months => s.max_interval_months))::date <= public.istanbul_today() + 60 then 'due_soon'
    else 'ok'
  end as interval_status,
  (nxt.planned_date is not null and last.reported_on is not null
    and nxt.planned_date > (last.reported_on + make_interval(months => s.max_interval_months))::date) as next_exceeds_limit
from public.audit_areas s
left join lateral (
  select max((a.reported_at at time zone 'Europe/Istanbul')::date) as reported_on
    from public.audits a where a.area_id = s.id and a.status = 'raporlandi'
) last on true
left join lateral (
  select min(a.planned_date) as planned_date
    from public.audits a where a.area_id = s.id and a.status = 'planlandi'
) nxt on true;
revoke all on public.audit_area_status from anon;
grant select on public.audit_area_status to authenticated;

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
grant select on public.audits_status to authenticated;

-- findings_status görünümüne denetim numarası (sona eklenir; mevcut kolon sırası korunur).
create or replace view public.findings_status with (security_invoker = true) as
select f.id, f.number, f.source, f.area_id, f.requirement_id, f.level, f.title, f.description, f.evidence, f.owner_id,
  f.raised_by, f.notified_at, f.original_due_date, f.due_date, f.status, f.repeat_of_id, f.closed_at, f.closed_by,
  f.closure_note, f.created_at, f.updated_at,
  a.code as area_code,
  a.name as area_name,
  o.full_name as owner_name,
  case
    when f.status = 'kapandi' then 'closed'
    when f.due_date is null then 'no_due'
    when f.due_date < public.istanbul_today() then 'overdue'
    when f.due_date = public.istanbul_today() then 'due_today'
    when f.due_date <= public.istanbul_today() + 7 then 'due_soon'
    else 'on_track'
  end as due_status,
  (f.due_date is not null and f.original_due_date is not null and f.due_date > f.original_due_date) as extended,
  rf.code as regulation_code,
  q.ref as requirement_ref,
  rp.number as repeat_of_number,
  f.audit_id,
  au.number as audit_number
from public.findings f
join public.audit_areas a on a.id = f.area_id
join public.profiles o on o.id = f.owner_id
left join public.requirements q on q.id = f.requirement_id
left join public.regulation_revisions rv on rv.id = q.revision_id
left join public.regulations rf on rf.id = rv.regulation_id
left join public.findings rp on rp.id = f.repeat_of_id
left join public.audits au on au.id = f.audit_id;
