-- Onay süresi (tasarım Bölüm 6, K3): 90/60/30 gün hatırlatma, süre dolunca 10 iş günü belge bekleme.

-- Güncel ve tarihi olan her onay için Direktör'e ve sahanın direktörüne birer iş; tekrar çalıştırmak aynı sonucu verir.
create or replace function public.sync_provider_approval_items()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  create temporary table if not exists wanted_items (approval_id uuid, owner_id uuid, due_date date, title text) on commit drop;
  truncate wanted_items;
  insert into wanted_items
  select distinct a.id, o.owner_id,
         case when a.valid_until >= public.istanbul_today() then a.valid_until else public.business_day_after(a.valid_until, 10) end,
         case when a.valid_until >= public.istanbul_today() then 'Onayın süresi doluyor: ' else 'Güncel onay belgesi bekleniyor: ' end
           || p.name || ', ' || a.name || ' (' || a.authority || ')'
    from public.provider_approvals a
    join public.provider_services s on s.id = a.service_id
    join public.service_providers p on p.id = s.provider_id
    join public.audit_areas r on r.id = s.area_id
    cross join lateral (values (public.first_active_with_role('compliance_manager')), (r.manager_id)) o (owner_id)
   where a.required and a.valid_until is not null and o.owner_id is not null
     and (s.status is null or s.status in ('onayli', 'kosullu', 'askida'))
     and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id);

  update public.due_items d
     set state = case when exists (select 1 from public.provider_approvals n where n.replaces_id = d.source_id) then 'done'::public.due_state else 'cancelled' end
   where d.source_table = 'provider_approvals' and d.state = 'open'
     and not exists (select 1 from wanted_items w where w.approval_id = d.source_id and w.owner_id = d.owner_id);
  update public.due_items d set due_date = w.due_date, title = w.title from wanted_items w
   where d.source_table = 'provider_approvals' and d.state = 'open' and d.source_id = w.approval_id and d.owner_id = w.owner_id
     and (d.due_date, d.title) is distinct from (w.due_date, w.title);
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'provider_approval', w.title, 'provider_approvals', w.approval_id, w.owner_id, w.due_date from wanted_items w
   where not exists (select 1 from public.due_items d where d.source_table = 'provider_approvals' and d.state = 'open'
                      and d.source_id = w.approval_id and d.owner_id = w.owner_id);
end $$;
revoke execute on function public.sync_provider_approval_items() from public, anon, authenticated, service_role;

create or replace function public.provider_approvals_changed()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.sync_provider_approval_items();
  return null;
end $$;
revoke execute on function public.provider_approvals_changed() from public, anon, authenticated, service_role;
create trigger provider_approvals_changed after insert on public.provider_approvals
  for each statement execute function public.provider_approvals_changed();
create trigger provider_services_status_changed after update of status on public.provider_services
  for each statement execute function public.provider_approvals_changed();

-- Günlük: iş tarihlerini eşitler, hatırlatmaları yazar. Bir gün çalışmazsa sonraki çalışma eksik hatırlatmayı tamamlar.
create or replace function public.run_provider_rules()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  n integer;
begin
  perform public.sync_provider_approval_items();
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, d.owner_id, x.reason, today
    from public.due_items d
    join public.provider_approvals a on a.id = d.source_id
    join public.profiles o on o.id = d.owner_id and o.active
    cross join lateral (select case when a.valid_until < today then 'approval_expired' when a.valid_until <= today + 30 then 'approval_30'
                                    when a.valid_until <= today + 60 then 'approval_60' when a.valid_until <= today + 90 then 'approval_90' end as reason) x
   where d.source_table = 'provider_approvals' and d.state = 'open' and x.reason is not null
     and not exists (select 1 from public.notifications k where k.due_item_id = d.id and k.recipient_id = d.owner_id and k.reason = x.reason)
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.run_provider_rules() from public, anon, authenticated;
grant execute on function public.run_provider_rules() to service_role;

-- Vade taramasından (05:00 UTC) önce: süresi dolan onayın işi yeni son güne taşınmış olur.
select cron.schedule('run-provider-rules', '55 4 * * *', $$select public.run_provider_rules()$$);

-- Geciken sağlayıcı işi üst yöneticiye taşınmaz: konu sorumlu müdüre yalnız operasyona etkisi olan kararla gider (K10).
-- Fonksiyonun kalanı 20261211000006 ile aynıdır.
create or replace function public.scan_due_items()
returns integer language plpgsql security definer set search_path = public, pg_temp set timezone = 'Europe/Istanbul' as $$
declare
  inserted integer;
  today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  with candidates as (
    select d.id, d.owner_id, d.source_table,
      case
        when d.due_date = today + 7 then 'due_in_7'
        when d.due_date = today then 'due_today'
        when d.due_date < today then 'overdue'
      end as reason
    from public.due_items d
    where d.state = 'open'
  ),
  role_holders as (
    select ur.user_id, ur.role
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where p.active and ur.role in ('safety_manager', 'accountable_manager')
  ),
  overdue as (
    select c.id, c.owner_id, m.id as manager_id
    from candidates c
    join public.profiles o on o.id = c.owner_id
    left join public.profiles m on m.id = o.manager_id and m.active
    where c.reason = 'overdue' and c.source_table not like 'provider\_%'
  ),
  targets as (
    select c.id, c.owner_id as recipient_id, c.reason
    from candidates c join public.profiles o on o.id = c.owner_id
    where c.reason is not null and o.active
    union all
    select ov.id, ov.manager_id, 'escalation'
    from overdue ov
    where ov.manager_id is not null
    union all
    select ov.id, rh.user_id, 'escalation'
    from overdue ov
    join role_holders rh on rh.user_id <> ov.owner_id
    where ov.manager_id is null
      and rh.role = case
        when exists (select 1 from role_holders s where s.role = 'safety_manager' and s.user_id <> ov.owner_id)
          then 'safety_manager'::public.app_role
        else 'accountable_manager'::public.app_role
      end
  )
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select distinct id, recipient_id, reason, today from targets
  on conflict do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end $$;
