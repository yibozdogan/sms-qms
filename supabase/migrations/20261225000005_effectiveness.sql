-- Etkinlik değerlendirmesi kapatmadan ayrılır (P-QM-003 5.10): Seviye 1'de kapanıştan 3 ay sonra, Seviye 2'de sahanın
-- sonraki planlı denetiminde ve en geç 12 ay içinde. Gözlem ayrıca değerlendirilmez.
-- Kapanmış bulgu değişmez; değerlendirme ayrı kayıttır. Etkisizse önceki bulguya bağlı yeni NCR açılır.

create type public.effectiveness_result as enum ('etkin', 'etkisiz');

create table public.finding_effectiveness_checks (
  id uuid primary key default gen_random_uuid(),
  finding_id uuid not null unique references public.findings(id),
  due_date date not null,
  result public.effectiveness_result,
  note text,
  evaluated_by uuid references public.profiles(id),
  evaluated_at timestamptz,
  follow_up_id uuid unique references public.findings(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((result is null) = (evaluated_at is null)),
  check (result is null or (evaluated_by is not null and nullif(btrim(note), '') is not null)),
  check (follow_up_id is null or result = 'etkisiz')
);
alter table public.finding_effectiveness_checks enable row level security;
revoke all on public.finding_effectiveness_checks from anon;
revoke insert, update, delete, truncate on public.finding_effectiveness_checks from authenticated;
create policy finding_effectiveness_checks_aal2 on public.finding_effectiveness_checks as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy finding_effectiveness_checks_active on public.finding_effectiveness_checks as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
create policy finding_effectiveness_checks_select on public.finding_effectiveness_checks for select to authenticated
  using (public.can_see_finding(finding_id));
select public.enable_server_timestamps('public.finding_effectiveness_checks');
select public.enable_audit('public.finding_effectiveness_checks');

-- Raporlanan denetim listede kalır: değerlendirme o denetimde yapılmalıydı, tarih bir sonrakine kaymaz.
create or replace function public.effectiveness_due(p_level public.finding_level, p_area uuid, p_closed date)
returns date language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_level = 'seviye_1' then (p_closed + interval '3 months')::date
    else least((p_closed + interval '12 months')::date,
               (select min(a.planned_date) from public.audits a
                 where a.area_id = p_area and a.type = 'planli' and a.status <> 'iptal' and a.planned_date > p_closed)) end;
$$;
revoke execute on function public.effectiveness_due(public.finding_level, uuid, date) from public, anon, authenticated, service_role;

create or replace function public.audits_sync_effectiveness()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.finding_effectiveness_checks c
     set due_date = public.effectiveness_due(f.level, f.area_id, (f.closed_at at time zone 'Europe/Istanbul')::date)
    from public.findings f
   where f.id = c.finding_id and f.area_id = new.area_id and f.level = 'seviye_2' and c.result is null
     and c.due_date is distinct from public.effectiveness_due(f.level, f.area_id, (f.closed_at at time zone 'Europe/Istanbul')::date);
  return null;
end $$;
create trigger audits_sync_effectiveness after insert or update of planned_date, status on public.audits
  for each row when (new.type = 'planli') execute function public.audits_sync_effectiveness();
revoke execute on function public.audits_sync_effectiveness() from public, anon, authenticated, service_role;

-- Değerlendirme işi etkin uyum yöneticisine açılır; tarih değişince eşitlenir, sonuç girilince kapanır.
create or replace function public.effectiveness_sync_due_item()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  owner uuid;
begin
  if tg_op = 'INSERT' then
    select ur.user_id into owner from public.user_roles ur join public.profiles p on p.id = ur.user_id
     where p.active and ur.role = 'compliance_manager' order by p.created_at, p.id limit 1;
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    select 'effectiveness', format('%s etkinlik değerlendirmesi: %s', f.number, f.title),
           'finding_effectiveness_checks', new.id, coalesce(owner, f.closed_by), new.due_date
      from public.findings f where f.id = new.finding_id;
  elsif new.result is not null then
    update public.due_items set state = 'done'
     where source_table = 'finding_effectiveness_checks' and source_id = new.id and state = 'open';
  else
    update public.due_items set due_date = new.due_date
     where source_table = 'finding_effectiveness_checks' and source_id = new.id and state = 'open';
  end if;
  return null;
end $$;
create trigger effectiveness_sync_due_item after insert or update on public.finding_effectiveness_checks
  for each row execute function public.effectiveness_sync_due_item();
revoke execute on function public.effectiveness_sync_due_item() from public, anon, authenticated, service_role;

create or replace function public.due_items_finding_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if old.source_table in ('findings', 'audits', 'finding_effectiveness_checks') and current_user in ('authenticated', 'anon')
     and (new.state, new.due_date, new.owner_id) is distinct from (old.state, old.due_date, old.owner_id) then
    raise exception 'Bulgu ve denetim işleri kendi ekranlarından yönetilir' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public.verify_finding(p_finding uuid, p_effective boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  if not public.is_cm_editor() then
    raise exception 'Doğrulamayı yalnız uyum yöneticisi yapar' using errcode = '42501';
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
    if f.level <> 'gozlem' then
      insert into public.finding_effectiveness_checks (finding_id, due_date)
      values (p_finding, public.effectiveness_due(f.level, f.area_id, public.istanbul_today()));
    end if;
  else
    if f.status <> 'dogrulama_bekliyor' then
      raise exception 'Yetersiz bulunacak uygulanmış CAP yok' using errcode = '23514';
    end if;
    update public.corrective_actions
       set status = 'reddedildi', reviewed_by = auth.uid(), reviewed_at = now(),
           review_note = 'Doğrulama: yetersiz. ' || btrim(p_note)
     where finding_id = p_finding;
    update public.findings set status = 'acik' where id = p_finding;
  end if;
end $$;

-- Yeni NCR'ın önceki bulguya bağlanması. findings_before_insert tekrar bağlantısını saha ve maddeden kendisi kurar;
-- bu tetikleyici ad sırasıyla ondan sonra çalışır ve yalnız record_effectiveness'in aynı işlemde açtığı bulguda
-- (sonucu "etkisiz", takip kaydı henüz boş) bağlantıyı önceki bulguya çevirir.
create or replace function public.findings_follow_up_link()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  previous uuid;
begin
  select c.finding_id into previous from public.finding_effectiveness_checks c
   where c.result = 'etkisiz' and c.follow_up_id is null;
  if previous is not null then
    new.repeat_of_id := previous;
  end if;
  return new;
end $$;
create trigger findings_follow_up_link before insert on public.findings
  for each row execute function public.findings_follow_up_link();
revoke execute on function public.findings_follow_up_link() from public, anon, authenticated, service_role;

-- Etkinse yalnız sonuç yazılır (null döner); etkisizse yeni NCR'ın kimliği döner.
create or replace function public.record_effectiveness(p_finding uuid, p_effective boolean, p_note text, p_level public.finding_level default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
  c public.finding_effectiveness_checks;
  new_id uuid;
begin
  if not public.is_cm_editor() then
    raise exception 'Etkinliği yalnız uyum yöneticisi değerlendirir' using errcode = '42501';
  end if;
  if p_effective is null then
    raise exception 'Etkinlik sonucunu seçin' using errcode = '23514';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Etkinlik değerlendirmesinin açıklaması zorunludur' using errcode = '23514';
  end if;
  select * into c from public.finding_effectiveness_checks where finding_id = p_finding for update;
  if c.id is null or c.result is not null then
    raise exception 'Bekleyen etkinlik değerlendirmesi yok' using errcode = '23514';
  end if;
  if not p_effective and (p_level is null or p_level = 'gozlem') then
    raise exception 'Yeni bulgunun seviyesini seçin (Seviye 1 veya Seviye 2)' using errcode = '23514';
  end if;
  update public.finding_effectiveness_checks
     set result = case when p_effective then 'etkin'::public.effectiveness_result else 'etkisiz'::public.effectiveness_result end,
         note = btrim(p_note), evaluated_by = auth.uid(), evaluated_at = now()
   where id = c.id;
  if p_effective then
    return null;
  end if;
  select * into f from public.findings where id = p_finding;
  insert into public.findings (source, area_id, requirement_id, level, title, description, owner_id)
  values ('uygunsuzluk_raporu', f.area_id, f.requirement_id, p_level, 'Etkisiz düzeltici faaliyet: ' || f.title,
          format('%s numaralı bulgunun düzeltici faaliyeti etkisiz bulundu. %s', f.number, btrim(p_note)), f.owner_id)
  returning id into new_id;
  update public.finding_effectiveness_checks set follow_up_id = new_id where id = c.id;
  return new_id;
end $$;
revoke execute on function public.record_effectiveness(uuid, boolean, text, public.finding_level) from public, anon, service_role;
grant execute on function public.record_effectiveness(uuid, boolean, text, public.finding_level) to authenticated;

-- Yeni alanlar sona eklenir; mevcut kolon sırası korunur.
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
  au.number as audit_number,
  f.escalated_at,
  case when f.source <> 'otorite_denetimi' and f.level <> 'seviye_1'
    then public.finding_extension_limit(f.original_due_date, f.notified_at) end as extension_limit,
  ec.due_date as effectiveness_due_on,
  ec.result as effectiveness_result,
  ec.note as effectiveness_note,
  ec.evaluated_at as effectiveness_at,
  ec.follow_up_id,
  fu.number as follow_up_number
from public.findings f
join public.audit_areas a on a.id = f.area_id
join public.profiles o on o.id = f.owner_id
left join public.requirements q on q.id = f.requirement_id
left join public.regulation_revisions rv on rv.id = q.revision_id
left join public.regulations rf on rf.id = rv.regulation_id
left join public.findings rp on rp.id = f.repeat_of_id
left join public.audits au on au.id = f.audit_id
left join public.finding_effectiveness_checks ec on ec.finding_id = f.id
left join public.findings fu on fu.id = ec.follow_up_id;
