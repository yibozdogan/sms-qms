-- Planlanmamış denetimin hatırlatması ve Sorumlu Müdür'ün üç aylık raporu (SHT-UYUMLULUK İZLEME Madde 9(16)).

-- Son tarihine 90 gün kalan ve planı olmayan denetim Direktör'e iş olur; plan yapılınca kapanır.
-- Geciken denetim yalnız gecikmiş görünür, statü önerisi doğurmaz (K4).
create or replace function public.sync_provider_audit_plan_items(p_service uuid default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  director uuid := public.first_active_with_role('compliance_manager');
  r record;
begin
  for r in
    select s.id, x.due_on, x.due_on <= public.istanbul_today() + 90 and s.status in ('onayli', 'kosullu') and not exists (
             select 1 from public.audits a where a.provider_service_id = s.id and a.purpose in ('ilk', 'periyodik') and a.status not in ('raporlandi', 'iptal')) as wanted,
           format('Denetimi planlayın: %s (%s), en geç %s', p.name, s.scope, to_char(x.due_on, 'DD.MM.YYYY')) as title
      from public.provider_services s join public.service_providers p on p.id = s.provider_id
      cross join lateral (select public.provider_audit_due(s.id) as due_on) x
     where p_service is null or s.id = p_service
  loop
    update public.due_items d set state = 'done'
     where d.source_table = 'provider_audit_due' and d.source_id = r.id and d.state = 'open' and (r.wanted is not true or d.due_date <> r.due_on);
    if r.wanted and director is not null then
      insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
      select 'audit', r.title, 'provider_audit_due', r.id, director, r.due_on
      on conflict (source_table, source_id) where state = 'open' and source_table in ('provider_suggestions', 'provider_audit_due')
      do update set owner_id = excluded.owner_id where due_items.owner_id <> excluded.owner_id;
    end if;
  end loop;
end $$;

create or replace function public.provider_audit_plan_changed()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.sync_provider_audit_plan_items(new.provider_service_id);
  return null;
end $$;
create or replace function public.provider_audit_due_changed()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.sync_provider_audit_plan_items(new.id);
  return null;
end $$;
create trigger audit_plan_sync after update of status, interval_audit_id, service_started_on on public.provider_services
  for each row execute function public.provider_audit_due_changed();
create trigger audit_plan_sync_insert after insert on public.audits
  for each row when (new.provider_service_id is not null) execute function public.provider_audit_plan_changed();
create trigger audit_plan_sync_update after update of status on public.audits
  for each row when (new.provider_service_id is not null) execute function public.provider_audit_plan_changed();

-- Biten çeyreğin raporu Sorumlu Müdür'e bir kez iş olur. Tarama gün atlarsa çeyreğin sonraki ilk çalışmasında açılır.
create or replace function public.open_provider_quarter_report()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  starts date := (date_trunc('quarter', today) - interval '3 months')::date;
  title_ text := 'Tedarikçi denetimi üç aylık raporunu okuyun: ' || to_char(starts, 'YYYY') || ' ' || to_char(starts, 'Q') || '. çeyrek';
  manager uuid := public.first_active_with_role('accountable_manager');
begin
  if manager is null
     or exists (select 1 from public.due_items d where d.source_table = 'provider_quarter' and d.title = title_)
     or not exists (select 1 from public.provider_status_events e where (e.created_at at time zone 'Europe/Istanbul')::date < date_trunc('quarter', today)::date) then
    return;
  end if;
  -- Kaynağın tek kaydı yoktur; kimliğin son bölümü dönemi taşır (2026 4. çeyrek: 202600000004), bağlantı buradan kurulur.
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  values ('action', title_, 'provider_quarter', ('00000000-0000-4000-8000-' || to_char(starts, 'YYYY') || '0000000' || to_char(starts, 'Q'))::uuid, manager, today + 14);
end $$;

create or replace function public.run_provider_rules()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  n integer;
begin
  perform public.sync_provider_approval_items();
  perform public.sync_provider_overdue_items();
  perform public.sync_provider_suggestions();
  perform public.sync_provider_audit_plan_items();
  perform public.open_provider_quarter_report();
  perform public.notify_provider_interval_limit();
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

revoke execute on function public.sync_provider_audit_plan_items(uuid), public.provider_audit_plan_changed(), public.provider_audit_due_changed(), public.open_provider_quarter_report() from public, anon, authenticated, service_role;
select public.sync_provider_audit_plan_items();
