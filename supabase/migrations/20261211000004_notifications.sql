create extension if not exists pg_cron;

-- notifications has no updated_at, so enable_server_timestamps is intentionally not attached; created_at is server default and no user role can write the table.
create table public.notifications (
  id bigint generated always as identity primary key,
  due_item_id uuid not null references public.due_items(id),
  recipient_id uuid not null references public.profiles(id),
  reason text not null check (reason in ('due_in_7', 'due_today', 'overdue', 'escalation')),
  for_date date not null,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique (due_item_id, recipient_id, reason, for_date)
);

alter table public.notifications enable row level security;
revoke all on public.notifications from anon;
revoke insert, update, delete, truncate on public.notifications from authenticated;
create policy notifications_own on public.notifications for select to authenticated
  using (recipient_id = auth.uid());

create or replace function public.scan_due_items()
returns integer language plpgsql security definer set search_path = public, pg_temp set timezone = 'Europe/Istanbul' as $$
declare
  inserted integer;
begin
  with candidates as (
    select d.id, d.owner_id,
      case
        when d.due_date = current_date + 7 then 'due_in_7'
        when d.due_date = current_date then 'due_today'
        when d.due_date < current_date then 'overdue'
      end as reason
    from public.due_items d
    where d.state = 'open'
  ),
  targets as (
    select c.id, c.owner_id as recipient_id, c.reason
    from candidates c join public.profiles o on o.id = c.owner_id
    where c.reason is not null and o.active
    union all
    select c.id, o.manager_id, 'escalation'
    from candidates c
    join public.profiles o on o.id = c.owner_id
    join public.profiles m on m.id = o.manager_id
    where c.reason = 'overdue' and o.active and m.active
  )
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select id, recipient_id, reason, current_date from targets
  on conflict do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end $$;

create or replace function public.mark_notifications_sent(ids bigint[])
returns void language sql security definer set search_path = public, pg_temp as $$
  update public.notifications set sent_at = now() where id = any(ids) and sent_at is null;
$$;

revoke execute on function public.scan_due_items() from public, anon, authenticated;
revoke execute on function public.mark_notifications_sent(bigint[]) from public, anon, authenticated;
grant execute on function public.scan_due_items() to service_role;
grant execute on function public.mark_notifications_sent(bigint[]) to service_role;

select public.enable_audit('public.notifications');

select cron.schedule('scan-due-items', '0 5 * * *', $$select public.scan_due_items()$$);
