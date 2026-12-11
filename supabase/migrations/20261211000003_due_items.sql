create type public.due_kind as enum ('action', 'cap', 'revision_approval', 'read_ack', 'authority_report', 'training');
create type public.due_state as enum ('open', 'done', 'cancelled');

create table public.due_items (
  id uuid primary key default gen_random_uuid(),
  kind public.due_kind not null,
  title text not null,
  source_table text not null,
  source_id uuid not null,
  owner_id uuid not null references public.profiles(id),
  due_date date not null,
  state public.due_state not null default 'open',
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index due_items_owner_open on public.due_items (owner_id) where state = 'open';

create or replace function public.due_items_completion()
returns trigger language plpgsql as $$
begin
  if new.state = 'done' and old.state <> 'done' then
    new.completed_at := now();
  elsif new.state <> 'done' then
    new.completed_at := null;
  else
    new.completed_at := old.completed_at;
  end if;
  return new;
end $$;

create or replace function public.due_items_insert_guard()
returns trigger language plpgsql as $$
begin
  new.completed_at := case when new.state = 'done' then now() else null end;
  return new;
end $$;

-- Yönetici olmayan sorumlu yalnızca kendi kaydında state'i open -> done yapabilir;
-- vade uzatma/iptal/devretme yönetici onayı gerektirir. auth.uid() null (migration/service) ise atlanır.
create or replace function public.due_items_owner_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or public.is_manager() then
    return new;
  end if;
  if new.kind is distinct from old.kind
     or new.title is distinct from old.title
     or new.source_table is distinct from old.source_table
     or new.source_id is distinct from old.source_id
     or new.owner_id is distinct from old.owner_id
     or new.due_date is distinct from old.due_date
     or (new.state is distinct from old.state and not (old.state = 'open' and new.state = 'done'))
  then
    raise exception 'Yalnızca yönetici vade, sorumlu veya içerik değiştirebilir' using errcode = '42501';
  end if;
  return new;
end $$;

create trigger due_items_owner_guard before update on public.due_items
  for each row execute function public.due_items_owner_guard();
create trigger due_items_completion before update on public.due_items
  for each row execute function public.due_items_completion();
create trigger due_items_insert_guard before insert on public.due_items
  for each row execute function public.due_items_insert_guard();

select public.enable_server_timestamps('public.due_items');
select public.enable_audit('public.due_items');

-- current_date, 20261211000001 migrasyonunda ayarlanan veritabanı saat dilimine (Europe/Istanbul) bağlıdır.
create view public.due_items_status with (security_invoker = true) as
select d.*,
  case
    when d.state <> 'open' then 'closed'
    when d.due_date < current_date then 'overdue'
    when d.due_date = current_date then 'due_today'
    when d.due_date <= current_date + 7 then 'due_soon'
    else 'on_track'
  end as status
from public.due_items d;

create or replace function public.my_due_counts()
returns table (status text, n bigint) language sql stable security invoker set search_path = public, pg_temp as $$
  select status, count(*) from public.due_items_status
  where owner_id = auth.uid() and state = 'open'
  group by status;
$$;

revoke all on public.due_items_status from anon;

alter table public.due_items enable row level security;
revoke all on public.due_items from anon;
revoke delete, truncate on public.due_items from authenticated;

create policy due_select on public.due_items for select to authenticated
  using (owner_id = auth.uid() or public.is_manager());
create policy due_insert on public.due_items for insert to authenticated
  with check (public.is_manager());
create policy due_update on public.due_items for update to authenticated
  using (owner_id = auth.uid() or public.is_manager())
  with check (owner_id = auth.uid() or public.is_manager());
