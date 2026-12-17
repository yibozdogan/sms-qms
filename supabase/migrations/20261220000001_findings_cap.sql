-- Compliance Monitoring, PR 1: bulgu ve CAP çekirdeği.
-- Dayanak: SHT-UYUMLULUK İZLEME 9(14)-(18); SHT-DENETİM 10(1), 11(1), 12(3).
-- Durum geçişleri yalnızca bu dosyadaki SECURITY DEFINER fonksiyonlarla yapılır: authenticated rolünün
-- durum, vade ve onay kolonlarında UPDATE yetkisi yoktur (kolon bazında yetki).

create type public.finding_level as enum ('seviye_1', 'seviye_2', 'gozlem');
create type public.finding_source as enum ('denetim', 'uygunsuzluk_raporu', 'otorite_denetimi');
create type public.finding_status as enum ('acik', 'cap_onay_bekliyor', 'cap_uygulaniyor', 'dogrulama_bekliyor', 'kapandi');
create type public.cap_status as enum ('taslak', 'onay_bekliyor', 'onaylandi', 'reddedildi', 'uygulandi');
create type public.extension_decision as enum ('bekliyor', 'onaylandi', 'reddedildi');

----------------------------------------------------------------------------
-- Yetki yardımcıları
----------------------------------------------------------------------------

-- Uyumluluk izleme yöneticisi veya admin: saha, bulgu, CAP onayı, ek süre kararı.
create or replace function public.is_cm_editor()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.has_role('compliance_manager') or public.has_role('admin');
$$;
revoke execute on function public.is_cm_editor() from public, anon;
grant execute on function public.is_cm_editor() to authenticated, service_role;

create or replace function public.istanbul_today()
returns date language sql stable set search_path = public, pg_temp as $$
  select (now() at time zone 'Europe/Istanbul')::date;
$$;
-- findings_status görünümü (security_invoker) kullandığı için authenticated da çalıştırır.
revoke execute on function public.istanbul_today() from public, anon;
grant execute on function public.istanbul_today() to authenticated, service_role;

----------------------------------------------------------------------------
-- Denetim sahaları
----------------------------------------------------------------------------

create table public.audit_areas (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9-]+$'),
  name text not null check (btrim(name) <> ''),
  -- Sahanın idari sorumlusu: bulgu ve CAP sahibi varsayılanı; PR 2'de denetçi bağımsızlığı (9(7)) buna göre denetlenir.
  manager_id uuid not null references public.profiles(id),
  max_interval_months integer not null default 24 check (max_interval_months between 1 and 24),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

----------------------------------------------------------------------------
-- Seviye bazlı azami süreler (SHT-DENETİM 11(1)); null = süre verilmez
----------------------------------------------------------------------------

create table public.finding_level_rules (
  level public.finding_level primary key,
  max_days integer check (max_days is null or max_days between 1 and 365),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (level = 'gozlem' or max_days is not null)
);
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null);

----------------------------------------------------------------------------
-- Bulgular
----------------------------------------------------------------------------

create table public.findings (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  source public.finding_source not null,
  area_id uuid not null references public.audit_areas(id),
  requirement_id uuid references public.requirements(id),
  level public.finding_level not null,
  title text not null check (btrim(title) <> ''),
  description text not null check (btrim(description) <> ''),
  evidence text,
  owner_id uuid not null references public.profiles(id),
  raised_by uuid references public.profiles(id),
  notified_at timestamptz not null default now(),
  original_due_date date,
  due_date date,
  status public.finding_status not null default 'acik',
  repeat_of_id uuid references public.findings(id),
  closed_at timestamptz,
  closed_by uuid references public.profiles(id),
  closure_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (level = 'gozlem' or due_date is not null),
  check (status <> 'kapandi' or (closed_at is not null and nullif(btrim(closure_note), '') is not null)),
  check (repeat_of_id is distinct from id)
);
create index findings_open_owner on public.findings (owner_id) where status <> 'kapandi';
create index findings_requirement on public.findings (requirement_id);

create table public.corrective_actions (
  id uuid primary key default gen_random_uuid(),
  finding_id uuid not null unique references public.findings(id),
  root_cause text,
  correction text,
  corrective_action text,
  preventive_action text,
  target_date date,
  status public.cap_status not null default 'taslak',
  submitted_at timestamptz,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  review_note text,
  implementation_note text,
  implemented_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.finding_extensions (
  id uuid primary key default gen_random_uuid(),
  finding_id uuid not null references public.findings(id),
  requested_by uuid not null references public.profiles(id),
  requested_due_date date not null,
  previous_due_date date not null,
  reason text not null check (btrim(reason) <> ''),
  decision public.extension_decision not null default 'bekliyor',
  decided_by uuid references public.profiles(id),
  decided_at timestamptz,
  decision_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (decision = 'bekliyor' or (decided_by is not null and decided_at is not null)),
  check (decision <> 'reddedildi' or nullif(btrim(decision_note), '') is not null)
);
create unique index finding_extensions_one_pending on public.finding_extensions (finding_id) where decision = 'bekliyor';

----------------------------------------------------------------------------
-- Bulgu tetikleyicileri: numara, sunucu zamanı, vade, tekrar tespiti, kilit
----------------------------------------------------------------------------

-- Seviyenin azami süresine göre son tarih; gözlemde null.
create or replace function public.finding_max_due(lvl public.finding_level, from_date date)
returns date language sql stable security definer set search_path = public, pg_temp as $$
  select from_date + r.max_days from public.finding_level_rules r where r.level = lvl;
$$;
revoke execute on function public.finding_max_due(public.finding_level, date) from public, anon, authenticated, service_role;

create or replace function public.findings_before_insert()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  yr text := to_char(now() at time zone 'Europe/Istanbul', 'YYYY');
  seq integer;
  today date := public.istanbul_today();
  max_due date;
  req_regulation uuid;
  req_ref text;
begin
  -- Yıl içinde sıra numarası; eşzamanlı eklemeler için yıl bazında kilit.
  perform pg_advisory_xact_lock(hashtext('findings_number_' || yr));
  select coalesce(max(split_part(number, '-', 3)::int), 0) + 1 into seq
    from public.findings where number like 'BLG-' || yr || '-%';
  new.number := format('BLG-%s-%s', yr, lpad(seq::text, 3, '0'));

  new.notified_at := now();
  new.raised_by := auth.uid();
  new.status := 'acik';
  new.closed_at := null;
  new.closed_by := null;
  new.closure_note := null;

  max_due := public.finding_max_due(new.level, today);
  if new.level = 'gozlem' then
    if new.due_date is not null and new.due_date < today then
      raise exception 'Vade bugünden önce olamaz' using errcode = '23514';
    end if;
  elsif new.due_date is null then
    new.due_date := max_due;
  elsif new.due_date < today then
    raise exception 'Vade bugünden önce olamaz' using errcode = '23514';
  elsif new.due_date > max_due then
    raise exception 'Vade, seviyenin azami süresini (% gün) aşamaz', max_due - today using errcode = '23514';
  end if;
  new.original_due_date := new.due_date;

  -- Tekrar eden bulgu: aynı sahada, aynı mevzuat maddesine (revizyondan bağımsız) son 24 ayda açılmış önceki bulgu.
  new.repeat_of_id := null;
  if new.requirement_id is not null then
    select rv.regulation_id, q.ref into req_regulation, req_ref
      from public.requirements q join public.regulation_revisions rv on rv.id = q.revision_id
     where q.id = new.requirement_id;
    select f.id into new.repeat_of_id
      from public.findings f
      join public.requirements q on q.id = f.requirement_id
      join public.regulation_revisions rv on rv.id = q.revision_id
     where f.area_id = new.area_id
       and rv.regulation_id = req_regulation and q.ref = req_ref
       and f.notified_at >= now() - interval '24 months'
     order by f.notified_at desc
     limit 1;
  end if;
  return new;
end $$;

create trigger findings_before_insert before insert on public.findings
  for each row execute function public.findings_before_insert();

-- Kullanıcı (authenticated) yalnız içerik kolonlarını günceller; kapanmış bulgu ve seviye kuralları korunur.
create or replace function public.findings_before_update()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.number is distinct from old.number or new.notified_at is distinct from old.notified_at
     or new.raised_by is distinct from old.raised_by or new.source is distinct from old.source
     or new.original_due_date is distinct from old.original_due_date
     or new.repeat_of_id is distinct from old.repeat_of_id then
    raise exception 'Bulgunun numarası, kaynağı, tebliğ zamanı ve tekrar bağlantısı değiştirilemez' using errcode = '42501';
  end if;
  if old.status = 'kapandi' then
    raise exception 'Kapanmış bulgu değiştirilemez' using errcode = '42501';
  end if;
  if new.level is distinct from old.level then
    if old.status <> 'acik' then
      raise exception 'Seviye yalnız CAP sunulmadan önce değiştirilebilir' using errcode = '23514';
    end if;
    if exists (select 1 from public.finding_extensions e where e.finding_id = old.id and e.decision = 'onaylandi') then
      raise exception 'Ek süre verilmiş bulgunun seviyesi değiştirilemez' using errcode = '23514';
    end if;
    -- Yeni seviyenin süresi tebliğ gününden yeniden hesaplanır.
    new.due_date := public.finding_max_due(new.level, (old.notified_at at time zone 'Europe/Istanbul')::date);
    new.original_due_date := new.due_date;
  end if;
  if new.level <> 'gozlem' and new.due_date is null then
    raise exception 'Seviye 1 ve 2 bulgunun vadesi olmalı' using errcode = '23514';
  end if;
  return new;
end $$;

create trigger findings_before_update before update on public.findings
  for each row execute function public.findings_before_update();

revoke execute on function public.findings_before_insert() from public, anon, authenticated, service_role;
revoke execute on function public.findings_before_update() from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- Vade motoru bağlantısı: her vadeli bulgu için bir 'cap' işi (sahibi bulgunun sorumlusu)
----------------------------------------------------------------------------

create or replace function public.findings_sync_due_item()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  item_title text := format('%s CAP: %s', new.number, new.title);
begin
  if tg_op = 'INSERT' then
    if new.due_date is not null then
      insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
      values ('cap', item_title, 'findings', new.id, new.owner_id, new.due_date);
    end if;
    return null;
  end if;

  if new.status = 'kapandi' then
    update public.due_items set state = 'done'
     where source_table = 'findings' and source_id = new.id and state = 'open';
  elsif new.due_date is null then
    update public.due_items set state = 'cancelled'
     where source_table = 'findings' and source_id = new.id and state = 'open';
  elsif exists (select 1 from public.due_items where source_table = 'findings' and source_id = new.id and state = 'open') then
    update public.due_items set due_date = new.due_date, owner_id = new.owner_id, title = item_title
     where source_table = 'findings' and source_id = new.id and state = 'open'
       and (due_date, owner_id, title) is distinct from (new.due_date, new.owner_id, item_title);
  else
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('cap', item_title, 'findings', new.id, new.owner_id, new.due_date);
  end if;
  return null;
end $$;

create trigger findings_sync_due_item after insert or update on public.findings
  for each row execute function public.findings_sync_due_item();
revoke execute on function public.findings_sync_due_item() from public, anon, authenticated, service_role;

-- Bulguya bağlı vade işi kullanıcı tarafından elle kapatılamaz; bulgu kapanınca kapanır.
create or replace function public.due_items_finding_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if old.source_table = 'findings' and current_user in ('authenticated', 'anon')
     and (new.state, new.due_date, new.owner_id) is distinct from (old.state, old.due_date, old.owner_id) then
    raise exception 'Bulgu işi bulgu ekranından yönetilir' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger due_items_finding_guard before update on public.due_items
  for each row execute function public.due_items_finding_guard();
revoke execute on function public.due_items_finding_guard() from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- CAP tetikleyicisi: içerik yalnız taslak / reddedildi durumunda yazılır
----------------------------------------------------------------------------

create or replace function public.corrective_actions_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new; -- durum geçişleri SECURITY DEFINER fonksiyonlardan gelir
  end if;
  if tg_op = 'INSERT' then
    if exists (select 1 from public.findings f where f.id = new.finding_id and f.status <> 'acik') then
      raise exception 'CAP yalnız açık bulguya yazılır' using errcode = '23514';
    end if;
    return new;
  end if;
  if old.status not in ('taslak', 'reddedildi') then
    raise exception 'Sunulmuş CAP değiştirilemez' using errcode = '42501';
  end if;
  if new.finding_id is distinct from old.finding_id then
    raise exception 'CAP başka bulguya taşınamaz' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger corrective_actions_guard before insert or update on public.corrective_actions
  for each row execute function public.corrective_actions_guard();
revoke execute on function public.corrective_actions_guard() from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- Görünürlük
----------------------------------------------------------------------------

-- Yöneticiler tüm bulguları; sorumlu, açan ve saha sorumlusu kendi bulgularını görür.
create or replace function public.can_see_finding(fid uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_manager() or exists (
    select 1 from public.findings f join public.audit_areas a on a.id = f.area_id
     where f.id = fid and auth.uid() in (f.owner_id, f.raised_by, a.manager_id)
  );
$$;
revoke execute on function public.can_see_finding(uuid) from public, anon;
grant execute on function public.can_see_finding(uuid) to authenticated, service_role;

create or replace function public.is_finding_owner(fid uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.findings f where f.id = fid and f.owner_id = auth.uid());
$$;
revoke execute on function public.is_finding_owner(uuid) from public, anon;
grant execute on function public.is_finding_owner(uuid) to authenticated, service_role;

----------------------------------------------------------------------------
-- Durum geçişleri (RPC)
----------------------------------------------------------------------------

create or replace function public.submit_cap(p_finding uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
  c public.corrective_actions;
begin
  select * into f from public.findings where id = p_finding for update;
  if f.id is null or not (f.owner_id = auth.uid() or public.is_cm_editor()) then
    raise exception 'CAP''i yalnız bulgunun sorumlusu veya uyum yöneticisi sunar' using errcode = '42501';
  end if;
  if f.status <> 'acik' then
    raise exception 'CAP yalnız açık bulgu için sunulur' using errcode = '23514';
  end if;
  select * into c from public.corrective_actions where finding_id = p_finding for update;
  if c.id is null or c.status not in ('taslak', 'reddedildi') then
    raise exception 'Sunulacak CAP taslağı yok' using errcode = '23514';
  end if;
  if nullif(btrim(c.root_cause), '') is null or nullif(btrim(c.correction), '') is null
     or nullif(btrim(c.corrective_action), '') is null or nullif(btrim(c.preventive_action), '') is null
     or c.target_date is null then
    raise exception 'Kök neden, düzeltme, düzeltici faaliyet, önleyici faaliyet ve hedef tarih zorunludur' using errcode = '23514';
  end if;
  if c.target_date < public.istanbul_today() then
    raise exception 'Hedef tarih bugünden önce olamaz' using errcode = '23514';
  end if;
  if f.due_date is not null and c.target_date > f.due_date then
    raise exception 'Hedef tarih bulgunun vadesini (%) aşamaz; gerekirse ek süre isteyin', to_char(f.due_date, 'DD.MM.YYYY') using errcode = '23514';
  end if;
  update public.corrective_actions
     set status = 'onay_bekliyor', submitted_at = now(), reviewed_by = null, reviewed_at = null
   where id = c.id;
  update public.findings set status = 'cap_onay_bekliyor' where id = p_finding;
end $$;

create or replace function public.review_cap(p_finding uuid, p_approve boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  c public.corrective_actions;
begin
  if not public.is_cm_editor() then
    raise exception 'CAP''i yalnız uyum yöneticisi değerlendirir' using errcode = '42501';
  end if;
  select * into c from public.corrective_actions where finding_id = p_finding for update;
  if c.id is null or c.status <> 'onay_bekliyor' then
    raise exception 'Onay bekleyen CAP yok' using errcode = '23514';
  end if;
  if not p_approve and nullif(btrim(p_note), '') is null then
    raise exception 'Ret gerekçesi zorunludur' using errcode = '23514';
  end if;
  update public.corrective_actions
     set status = case when p_approve then 'onaylandi'::public.cap_status else 'reddedildi'::public.cap_status end,
         reviewed_by = auth.uid(), reviewed_at = now(), review_note = nullif(btrim(p_note), '')
   where id = c.id;
  update public.findings
     set status = case when p_approve then 'cap_uygulaniyor'::public.finding_status else 'acik'::public.finding_status end
   where id = p_finding;
end $$;

create or replace function public.mark_cap_implemented(p_finding uuid, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  select * into f from public.findings where id = p_finding for update;
  if f.id is null or not (f.owner_id = auth.uid() or public.is_cm_editor()) then
    raise exception 'Uygulamayı yalnız bulgunun sorumlusu veya uyum yöneticisi bildirir' using errcode = '42501';
  end if;
  if f.status <> 'cap_uygulaniyor' then
    raise exception 'Uygulama yalnız onaylı CAP için bildirilir' using errcode = '23514';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Uygulama açıklaması (yapılanlar ve kanıt) zorunludur' using errcode = '23514';
  end if;
  update public.corrective_actions
     set status = 'uygulandi', implementation_note = btrim(p_note), implemented_at = now()
   where finding_id = p_finding;
  update public.findings set status = 'dogrulama_bekliyor' where id = p_finding;
end $$;

-- Etkinlik doğrulaması: etkinse bulgu kapanır; değilse CAP reddedilir ve bulgu yeniden açılır.
-- Gözlem, CAP olmadan da gerekçeyle kapatılabilir.
create or replace function public.verify_finding(p_finding uuid, p_effective boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  if not public.is_cm_editor() then
    raise exception 'Etkinlik doğrulamasını yalnız uyum yöneticisi yapar' using errcode = '42501';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Doğrulama açıklaması zorunludur' using errcode = '23514';
  end if;
  select * into f from public.findings where id = p_finding for update;
  if f.id is null then
    raise exception 'Bulgu bulunamadı' using errcode = '23514';
  end if;
  if not (f.status = 'dogrulama_bekliyor' or (f.level = 'gozlem' and f.status = 'acik'
          and not exists (select 1 from public.corrective_actions c where c.finding_id = f.id and c.status <> 'taslak'))) then
    raise exception 'Bulgu doğrulama aşamasında değil' using errcode = '23514';
  end if;
  if p_effective then
    update public.findings
       set status = 'kapandi', closed_at = now(), closed_by = auth.uid(), closure_note = btrim(p_note)
     where id = p_finding;
  else
    if f.status <> 'dogrulama_bekliyor' then
      raise exception 'Etkisiz bulunacak uygulanmış CAP yok' using errcode = '23514';
    end if;
    update public.corrective_actions
       set status = 'reddedildi', reviewed_by = auth.uid(), reviewed_at = now(),
           review_note = 'Etkinlik doğrulaması: etkisiz. ' || btrim(p_note)
     where finding_id = p_finding;
    update public.findings set status = 'acik' where id = p_finding;
  end if;
end $$;

-- Ek süre kararı: yalnız uyum yöneticisi / sorumlu müdür / admin, talep edenden farklı biri verir.
-- Yeni vade, karar gününden itibaren seviyenin azami süresini aşamaz (SHT-DENETİM 12(3)).
create or replace function public.decide_extension(p_extension uuid, p_approve boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e public.finding_extensions;
  f public.findings;
  max_due date;
begin
  if not (public.is_cm_editor() or public.has_role('accountable_manager')) then
    raise exception 'Ek süre kararını uyum yöneticisi veya sorumlu müdür verir' using errcode = '42501';
  end if;
  select * into e from public.finding_extensions where id = p_extension for update;
  if e.id is null or e.decision <> 'bekliyor' then
    raise exception 'Karar bekleyen ek süre talebi yok' using errcode = '23514';
  end if;
  if e.requested_by = auth.uid() then
    raise exception 'Ek süre talebini talep eden kişi onaylayamaz' using errcode = '42501';
  end if;
  if not p_approve and nullif(btrim(p_note), '') is null then
    raise exception 'Ret gerekçesi zorunludur' using errcode = '23514';
  end if;
  select * into f from public.findings where id = e.finding_id for update;
  if f.status = 'kapandi' then
    raise exception 'Kapanmış bulgu için ek süre verilemez' using errcode = '23514';
  end if;
  if p_approve then
    max_due := public.finding_max_due(f.level, public.istanbul_today());
    if max_due is not null and e.requested_due_date > max_due then
      raise exception 'Yeni vade seviyenin azami süresini aşamaz (en geç %)', to_char(max_due, 'DD.MM.YYYY') using errcode = '23514';
    end if;
    if f.due_date is not null and e.requested_due_date <= f.due_date then
      raise exception 'Yeni vade mevcut vadeden sonra olmalı' using errcode = '23514';
    end if;
    update public.findings set due_date = e.requested_due_date where id = f.id;
  end if;
  update public.finding_extensions
     set decision = case when p_approve then 'onaylandi'::public.extension_decision else 'reddedildi'::public.extension_decision end,
         decided_by = auth.uid(), decided_at = now(), decision_note = nullif(btrim(p_note), '')
   where id = e.id;
end $$;

-- Ek süre talebi: sunucu tarafı alanları doldurur.
create or replace function public.finding_extensions_before_insert()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  select * into f from public.findings where id = new.finding_id;
  if f.id is null or f.status = 'kapandi' then
    raise exception 'Ek süre yalnız açık bulgu için istenir' using errcode = '23514';
  end if;
  if f.due_date is null then
    raise exception 'Vadesi olmayan bulgu için ek süre istenmez' using errcode = '23514';
  end if;
  if new.requested_due_date <= f.due_date then
    raise exception 'İstenen vade mevcut vadeden sonra olmalı' using errcode = '23514';
  end if;
  new.requested_by := auth.uid();
  new.previous_due_date := f.due_date;
  new.decision := 'bekliyor';
  new.decided_by := null;
  new.decided_at := null;
  new.decision_note := null;
  return new;
end $$;
create trigger finding_extensions_before_insert before insert on public.finding_extensions
  for each row execute function public.finding_extensions_before_insert();
revoke execute on function public.finding_extensions_before_insert() from public, anon, authenticated, service_role;

do $$
declare
  fn text;
begin
  foreach fn in array array['submit_cap(uuid)', 'review_cap(uuid, boolean, text)', 'mark_cap_implemented(uuid, text)',
                            'verify_finding(uuid, boolean, text)', 'decide_extension(uuid, boolean, text)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
end $$;

----------------------------------------------------------------------------
-- Yetkiler ve RLS
----------------------------------------------------------------------------

do $$
declare
  t text;
begin
  foreach t in array array['audit_areas', 'finding_level_rules', 'findings', 'corrective_actions', 'finding_extensions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke delete, truncate on public.%I from authenticated', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2())', t || '_aal2', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user())', t || '_active', t);
    perform public.enable_server_timestamps(format('public.%I', t)::regclass);
    perform public.enable_audit(format('public.%I', t)::regclass);
  end loop;
end $$;

-- Sahalar ve seviye kuralları: herkes okur, uyum yöneticisi yazar.
create policy audit_areas_select on public.audit_areas for select to authenticated using (true);
create policy audit_areas_insert on public.audit_areas for insert to authenticated with check (public.is_cm_editor());
create policy audit_areas_update on public.audit_areas for update to authenticated
  using (public.is_cm_editor()) with check (public.is_cm_editor());
revoke insert on public.finding_level_rules from authenticated;
create policy finding_level_rules_select on public.finding_level_rules for select to authenticated using (true);
create policy finding_level_rules_update on public.finding_level_rules for update to authenticated
  using (public.is_cm_editor()) with check (public.is_cm_editor());
revoke update on public.finding_level_rules from authenticated;
grant update (max_days) on public.finding_level_rules to authenticated;

-- Bulgular: yöneticiler açar; yalnız uyum yöneticisi içerik düzeltir. Durum/vade kolonları yalnız RPC ile değişir.
create policy findings_select on public.findings for select to authenticated using (public.can_see_finding(id));
create policy findings_insert on public.findings for insert to authenticated with check (public.is_manager());
create policy findings_update on public.findings for update to authenticated
  using (public.is_cm_editor()) with check (public.is_cm_editor());
revoke update on public.findings from authenticated;
grant update (area_id, requirement_id, level, title, description, evidence, owner_id) on public.findings to authenticated;

-- CAP: bulgunun sorumlusu veya uyum yöneticisi yazar.
create policy corrective_actions_select on public.corrective_actions for select to authenticated
  using (public.can_see_finding(finding_id));
create policy corrective_actions_insert on public.corrective_actions for insert to authenticated
  with check (public.is_finding_owner(finding_id) or public.is_cm_editor());
create policy corrective_actions_update on public.corrective_actions for update to authenticated
  using (public.is_finding_owner(finding_id) or public.is_cm_editor())
  with check (public.is_finding_owner(finding_id) or public.is_cm_editor());
revoke insert, update on public.corrective_actions from authenticated;
grant insert (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) on public.corrective_actions to authenticated;
grant update (root_cause, correction, corrective_action, preventive_action, target_date) on public.corrective_actions to authenticated;

-- Ek süre: bulgunun sorumlusu veya uyum yöneticisi ister; karar decide_extension ile.
create policy finding_extensions_select on public.finding_extensions for select to authenticated
  using (public.can_see_finding(finding_id));
create policy finding_extensions_insert on public.finding_extensions for insert to authenticated
  with check (public.is_finding_owner(finding_id) or public.is_cm_editor());
revoke insert, update on public.finding_extensions from authenticated;
grant insert (id, finding_id, requested_due_date, reason) on public.finding_extensions to authenticated;

----------------------------------------------------------------------------
-- Pano ve listeler tek görünümden (spec sabit kural 4)
----------------------------------------------------------------------------

create view public.findings_status with (security_invoker = true) as
select f.*,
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
  rp.number as repeat_of_number
from public.findings f
join public.audit_areas a on a.id = f.area_id
join public.profiles o on o.id = f.owner_id
left join public.requirements q on q.id = f.requirement_id
left join public.regulation_revisions rv on rv.id = q.revision_id
left join public.regulations rf on rf.id = rv.regulation_id
left join public.findings rp on rp.id = f.repeat_of_id;

revoke all on public.findings_status from anon;
grant select on public.findings_status to authenticated;
