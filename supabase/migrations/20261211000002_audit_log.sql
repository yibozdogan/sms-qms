create table public.audit_log (
  id bigint generated always as identity primary key,
  occurred_at timestamptz not null default clock_timestamp(),
  actor_id uuid,
  table_name text not null,
  record_id text not null,
  action text not null check (action in ('INSERT', 'UPDATE', 'DELETE')),
  old_data jsonb,
  new_data jsonb
);

create or replace function public.audit_trigger()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  row_data jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
  insert into public.audit_log (occurred_at, actor_id, table_name, record_id, action, old_data, new_data)
  values (
    clock_timestamp(),
    auth.uid(),
    tg_table_name,
    coalesce(row_data->>'id', (row_data->>'user_id') || coalesce(':' || (row_data->>'role'), ''), '?'),
    tg_op,
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end
  );
  return coalesce(new, old);
end $$;

create or replace function public.audit_log_immutable()
returns trigger language plpgsql as $$
begin
  raise exception 'audit_log is append-only';
end $$;

create or replace function public.audit_log_insert_guard()
returns trigger language plpgsql as $$
begin
  if pg_trigger_depth() <= 1 then
    raise exception 'audit_log is append-only';
  end if;
  new.occurred_at := clock_timestamp();
  return new;
end $$;

create trigger audit_log_no_update_delete before update or delete on public.audit_log
  for each row execute function public.audit_log_immutable();
create trigger audit_log_no_truncate before truncate on public.audit_log
  for each statement execute function public.audit_log_immutable();

create trigger audit_log_insert_guard before insert on public.audit_log
  for each row execute function public.audit_log_insert_guard();

alter table public.audit_log enable always trigger audit_log_no_update_delete;
alter table public.audit_log enable always trigger audit_log_no_truncate;
alter table public.audit_log enable always trigger audit_log_insert_guard;

revoke all on public.audit_log from public, anon, authenticated, service_role;
grant select on public.audit_log to authenticated;
revoke execute on function public.audit_trigger() from public;
revoke execute on function public.audit_log_immutable() from public;
revoke execute on function public.audit_log_insert_guard() from public;

alter table public.audit_log enable row level security;
create policy audit_select on public.audit_log for select to authenticated
  using (public.has_role('admin') or public.has_role('compliance_manager') or public.has_role('accountable_manager'));

create or replace function public.enable_audit(t regclass)
returns void language plpgsql set search_path = public, pg_temp as $$
begin
  execute format(
    'create trigger audit_%s after insert or update or delete on %s for each row execute function public.audit_trigger()',
    replace(t::text, '.', '_'), t
  );
  execute format('alter table %s enable always trigger audit_%s', t, replace(t::text, '.', '_'));
end $$;

revoke execute on function public.enable_audit(regclass) from public, anon, authenticated;

select public.enable_audit('public.profiles');
select public.enable_audit('public.user_roles');
