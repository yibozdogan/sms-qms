-- Bildirim teslimi (I2) ve eskalasyon alıcısı (I3).

----------------------------------------------------------------------------
-- I2: Kalıcı olarak başarısız olan bildirimler kuyruğu tıkamasın
----------------------------------------------------------------------------

alter table public.notifications
  add column attempts int not null default 0,
  add column last_error text,
  add column failed_at timestamptz;

create index notifications_pending on public.notifications (attempts, id) where sent_at is null;

create or replace function public.mark_notification_failed(id bigint, err text)
returns void language sql security definer set search_path = public, pg_temp as $$
  update public.notifications n
     set attempts = n.attempts + 1,
         last_error = left(coalesce(mark_notification_failed.err, ''), 500),
         failed_at = now()
   where n.id = mark_notification_failed.id and n.sent_at is null;
$$;

revoke execute on function public.mark_notification_failed(bigint, text) from public, anon, authenticated, service_role;
grant execute on function public.mark_notification_failed(bigint, text) to service_role;

----------------------------------------------------------------------------
-- I3: Gecikmiş iş sessiz kalmaz
--  - Sahip bildirimi (due_in_7, due_today, overdue) yalnızca aktif sahibe gider.
--  - Eskalasyon: sahibin aktif yöneticisi; yoksa (sahip pasif olsa bile) aktif safety_manager'lar,
--    aktif safety_manager yoksa aktif accountable_manager'lar. Sahip kendisine eskalasyon almaz.
----------------------------------------------------------------------------

create or replace function public.scan_due_items()
returns integer language plpgsql security definer set search_path = public, pg_temp set timezone = 'Europe/Istanbul' as $$
declare
  inserted integer;
  today date := (now() at time zone 'Europe/Istanbul')::date;
begin
  with candidates as (
    select d.id, d.owner_id,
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
    where c.reason = 'overdue'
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

revoke execute on function public.scan_due_items() from public, anon, authenticated;
grant execute on function public.scan_due_items() to service_role;
