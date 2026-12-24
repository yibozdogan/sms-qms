-- Süresinde kapatılamayan Seviye 2 bulgu Seviye 1'e yükselir, yeni süre verilmez, sorumlu müdüre hemen bildirilir
-- (P-QM-007 5.10(4), K6). Otorite denetimi bulguları yükseltilmez (5.9(4)).
-- Kural kapalı gelir: Direktör, süresi geçmiş mevcut bulguların listesini görüp açar.

alter table public.findings add column escalated_at timestamptz;

create table public.finding_rule_settings (
  id boolean primary key default true check (id),
  escalation_enabled_at timestamptz,
  escalation_enabled_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((escalation_enabled_at is null) = (escalation_enabled_by is null))
);
insert into public.finding_rule_settings default values;
alter table public.finding_rule_settings enable row level security;
revoke all on public.finding_rule_settings from anon;
revoke insert, update, delete, truncate on public.finding_rule_settings from authenticated;
create policy finding_rule_settings_aal2 on public.finding_rule_settings as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy finding_rule_settings_active on public.finding_rule_settings as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
create policy finding_rule_settings_select on public.finding_rule_settings for select to authenticated using (public.is_manager());
select public.enable_server_timestamps('public.finding_rule_settings');
select public.enable_audit('public.finding_rule_settings');

-- Yükseltilecek bulgular tek yerden tanımlanır: ekran, açma işlemi ve günlük kural aynı listeyi kullanır.
create view public.findings_to_escalate with (security_invoker = true) as
select f.id, f.number, f.title, f.owner_id, f.due_date
  from public.findings f
 where f.level = 'seviye_2' and f.status <> 'kapandi' and f.source <> 'otorite_denetimi'
   and f.escalated_at is null and f.due_date < public.istanbul_today();
revoke all on public.findings_to_escalate from anon;
revoke insert, update, delete, truncate on public.findings_to_escalate from authenticated;
grant select on public.findings_to_escalate to authenticated;

alter table public.notifications drop constraint notifications_reason_check;
alter table public.notifications add constraint notifications_reason_check
  check (reason in ('due_in_7', 'due_today', 'overdue', 'escalation', 'level_raised', 'extension_pending'));

-- Yükseltmede kapanan talepte karar veren kişi yoktur; karar zamanı ve gerekçesi yine zorunludur.
alter table public.finding_extensions drop constraint finding_extensions_check;
alter table public.finding_extensions add constraint finding_extensions_check
  check (decision = 'bekliyor' or (decided_at is not null and (decided_by is not null or decision = 'reddedildi')));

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
  if old.escalated_at is not null and (new.level, new.escalated_at) is distinct from (old.level, old.escalated_at) then
    raise exception 'Süresi geçtiği için yükseltilmiş bulgunun seviyesi değiştirilemez' using errcode = '23514';
  end if;
  -- Süre aşımıyla yükseltme (run_finding_rules): yeni süre verilmez, vade olduğu gibi kalır (K6).
  if new.level is distinct from old.level and new.escalated_at is null then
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
  -- Süresi geçmiş bulguda ek süre verilmediği için CAP'in sunulabilmesi gerekir; vade değişmez, bulgu gecikmiş kalır.
  if f.due_date >= public.istanbul_today() and c.target_date > f.due_date then
    raise exception 'Hedef tarih bulgunun vadesini (%) aşamaz; gerekirse ek süre isteyin', to_char(f.due_date, 'DD.MM.YYYY') using errcode = '23514';
  end if;
  update public.corrective_actions
     set status = 'onay_bekliyor', submitted_at = now(), reviewed_by = null, reviewed_at = null
   where id = c.id;
  update public.findings set status = 'cap_onay_bekliyor' where id = p_finding;
end $$;

create or replace function public.escalate_level2_findings()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f record;
  n integer := 0;
begin
  for f in
    select x.id from public.findings x
     where x.id in (select t.id from public.findings_to_escalate t) order by x.number for update
  loop
    update public.finding_extensions
       set decision = 'reddedildi', decided_at = now(),
           decision_note = 'Süre karar verilmeden doldu; bulgu Seviye 1''e yükseldi.'
     where finding_id = f.id and decision = 'bekliyor';
    update public.findings set level = 'seviye_1', escalated_at = now() where id = f.id;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date)
    select d.id, ur.user_id, 'level_raised', public.istanbul_today()
      from public.due_items d
      join public.user_roles ur on ur.role in ('accountable_manager', 'compliance_manager')
      join public.profiles p on p.id = ur.user_id and p.active
     where d.source_table = 'findings' and d.source_id = f.id and d.state = 'open'
    on conflict do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function public.escalate_level2_findings() from public, anon, authenticated, service_role;

-- Günlük kural: (1) karar bekleyen ek süre için 7 gün kala ve son gün Direktör'e hatırlatma, (2) süresi geçen Seviye 1 için
-- sorumlu müdüre ilk gün bildirim (5.10(1); haftalık bildirim sürer), (3) kural açıksa yükseltme.
create or replace function public.run_finding_rules()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
begin
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, ur.user_id, 'extension_pending', today
    from public.finding_extensions e
    join public.due_items d on d.source_table = 'findings' and d.source_id = e.finding_id and d.state = 'open'
    join public.user_roles ur on ur.role = 'compliance_manager'
    join public.profiles p on p.id = ur.user_id and p.active
   where e.decision = 'bekliyor' and d.due_date in (today, today + 7)
  on conflict do nothing;

  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, ur.user_id, 'escalation', today
    from public.findings f
    join public.due_items d on d.source_table = 'findings' and d.source_id = f.id and d.state = 'open'
    join public.user_roles ur on ur.role = 'accountable_manager'
    join public.profiles p on p.id = ur.user_id and p.active
   where f.level = 'seviye_1' and f.status <> 'kapandi' and f.due_date < today and f.escalated_at is null
     and not exists (select 1 from public.notifications n where n.due_item_id = d.id and n.recipient_id = ur.user_id
                      and n.reason = 'escalation' and n.for_date > f.due_date)
  on conflict do nothing;

  if not exists (select 1 from public.finding_rule_settings where escalation_enabled_at is not null) then
    return 0;
  end if;
  return public.escalate_level2_findings();
end $$;
revoke execute on function public.run_finding_rules() from public, anon, authenticated;
grant execute on function public.run_finding_rules() to service_role;

-- Direktör ekranda gördüğü listeyi onaylayarak kuralı açar; liste arada değiştiyse işlem durur.
create or replace function public.enable_level_escalation(p_reviewed uuid[])
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Yükseltme kuralını yalnız Emniyet ve Uyumluluk İzleme Direktörü açar' using errcode = '42501';
  end if;
  perform 1 from public.finding_rule_settings where escalation_enabled_at is null for update;
  if not found then
    raise exception 'Yükseltme kuralı zaten açık' using errcode = '23514';
  end if;
  if exists (select 1 from public.findings_to_escalate t where t.id <> all (coalesce(p_reviewed, '{}'::uuid[]))) then
    raise exception 'Liste değişti; sayfayı yenileyip yeniden inceleyin' using errcode = '23514';
  end if;
  update public.finding_rule_settings set escalation_enabled_at = now(), escalation_enabled_by = auth.uid() where id;
  return public.escalate_level2_findings();
end $$;
revoke execute on function public.enable_level_escalation(uuid[]) from public, anon, service_role;
grant execute on function public.enable_level_escalation(uuid[]) to authenticated;

-- Vade taramasından (05:00 UTC) sonra, e-posta gönderiminden (05:15 UTC) önce.
select cron.schedule('run-finding-rules', '5 5 * * *', $$select public.run_finding_rules()$$);
