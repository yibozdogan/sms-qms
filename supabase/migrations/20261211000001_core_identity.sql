alter database postgres set timezone to 'Europe/Istanbul';

create type public.app_role as enum (
  'admin', 'accountable_manager', 'safety_manager', 'compliance_manager',
  'post_holder', 'flight_crew', 'staff'
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  full_name text not null,
  email text not null unique,
  manager_id uuid references public.profiles(id),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_roles (
  user_id uuid not null references public.profiles(id),
  role public.app_role not null,
  primary key (user_id, role)
);

create or replace function public.has_role(r public.app_role)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_roles where user_id = auth.uid() and role = r);
$$;

create or replace function public.is_manager()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from user_roles
    where user_id = auth.uid()
      and role in ('admin', 'accountable_manager', 'safety_manager', 'compliance_manager')
  );
$$;

create or replace function public.set_server_timestamps()
returns trigger language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.updated_at := now();
  else
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;
  return new;
end $$;

create or replace function public.enable_server_timestamps(t regclass)
returns void language plpgsql as $$
begin
  execute format(
    'create trigger ts_%s before insert or update on %s for each row execute function public.set_server_timestamps()',
    replace(t::text, '.', '_'), t
  );
end $$;

select public.enable_server_timestamps('public.profiles');

alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;

create policy profiles_select on public.profiles for select to authenticated using (true);
create policy profiles_admin_write on public.profiles for all to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));
create policy roles_select on public.user_roles for select to authenticated using (true);
create policy roles_admin_write on public.user_roles for all to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));
