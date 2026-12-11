-- Güvenlik sertleştirmesi (Plan 1 son inceleme bulguları C1, C2, I1, M3, M5).
-- Eski migration'lar değiştirilmez; burada yeniden tanımlanır.

----------------------------------------------------------------------------
-- C1: Ayrıcalık tabanı (privilege baseline)
----------------------------------------------------------------------------

-- enable_server_timestamps: sabit search_path, pg_class'tan tırnaklanmış tetikleyici adı, idempotent.
create or replace function public.enable_server_timestamps(t regclass)
returns void language plpgsql set search_path = public, pg_temp as $$
declare
  trigger_name text;
begin
  select format('%I', 'ts_' || c.relname) into trigger_name
  from pg_catalog.pg_class c where c.oid = t;
  execute format('drop trigger if exists %s on %s', trigger_name, t);
  execute format(
    'create trigger %s before insert or update on %s for each row execute function public.set_server_timestamps()',
    trigger_name, t
  );
end $$;

-- enable_audit: aynı desen; tetikleyici ALWAYS etkin (replica modunda da çalışır).
create or replace function public.enable_audit(t regclass)
returns void language plpgsql set search_path = public, pg_temp as $$
declare
  trigger_name text;
begin
  select format('%I', 'audit_' || c.relname) into trigger_name
  from pg_catalog.pg_class c where c.oid = t;
  execute format('drop trigger if exists %s on %s', trigger_name, t);
  execute format(
    'create trigger %s after insert or update or delete on %s for each row execute function public.audit_trigger()',
    trigger_name, t
  );
  execute format('alter table %s enable always trigger %s', t, trigger_name);
end $$;

-- Yalnızca migration (postgres) çağırabilir. Supabase anon/authenticated/service_role'a açık
-- EXECUTE verdiği için "from public" tek başına yetmez; roller tek tek sayılır.
revoke execute on function public.enable_server_timestamps(regclass) from public, anon, authenticated, service_role;
revoke execute on function public.enable_audit(regclass) from public, anon, authenticated, service_role;

-- Tetikleyici fonksiyonları doğrudan çağrılmaz; tetikleyiciler EXECUTE yetkisinden bağımsız çalışır.
revoke execute on function public.set_server_timestamps() from public, anon, authenticated, service_role;
revoke execute on function public.audit_trigger() from public, anon, authenticated, service_role;
revoke execute on function public.audit_log_immutable() from public, anon, authenticated, service_role;
revoke execute on function public.audit_log_insert_guard() from public, anon, authenticated, service_role;
revoke execute on function public.due_items_completion() from public, anon, authenticated, service_role;
revoke execute on function public.due_items_insert_guard() from public, anon, authenticated, service_role;
revoke execute on function public.due_items_owner_guard() from public, anon, authenticated, service_role;

-- Supabase varsayılan ayrıcalıkları TRIGGER/TRUNCATE/REFERENCES verir; istemci rolleri bunlara ihtiyaç duymaz.
revoke trigger, truncate, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke trigger, truncate, references on tables from anon, authenticated;

-- Uygulama anon rolüyle hiçbir tabloya erişmez (tüm politikalar "to authenticated").
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;

-- Yeni fonksiyonlar varsayılan olarak public/anon'a açılmaz; gereken yetki açıkça verilir.
alter default privileges in schema public revoke execute on functions from public, anon;
-- PUBLIC'in fonksiyon EXECUTE hakkı şema bazlı değil, global varsayılandır; şema bazlı REVOKE onu
-- kaldırmaz (yalnızca şema bazlı GRANT'ı geri alır). Bu yüzden postgres için global olarak da kaldırılır.
alter default privileges revoke execute on functions from public;
revoke execute on function public.my_due_counts() from public, anon;
grant execute on function public.my_due_counts() to authenticated;

----------------------------------------------------------------------------
-- C2: MFA (aal2) veritabanında zorunlu
----------------------------------------------------------------------------

create or replace function public.is_aal2()
returns boolean language sql stable set search_path = public, pg_temp as $$
  select coalesce(auth.jwt()->>'aal', '') = 'aal2';
$$;

revoke execute on function public.is_aal2() from public, anon;
grant execute on function public.is_aal2() to authenticated, service_role;

create or replace function public.has_role(r public.app_role)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_aal2() and exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.user_id = auth.uid() and ur.role = r and p.active = true
  );
$$;

create or replace function public.is_manager()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_aal2() and exists (
    select 1
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where ur.user_id = auth.uid()
      and p.active = true
      and ur.role in ('admin', 'accountable_manager', 'safety_manager', 'compliance_manager')
  );
$$;

revoke execute on function public.has_role(public.app_role) from public, anon;
revoke execute on function public.is_manager() from public, anon;
grant execute on function public.has_role(public.app_role) to authenticated, service_role;
grant execute on function public.is_manager() to authenticated, service_role;

-- RESTRICTIVE: diğer tüm politikalarla AND'lenir; aal1 (yalnız şifre) oturum hiçbir satırı göremez/yazamaz.
create policy profiles_aal2 on public.profiles as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy user_roles_aal2 on public.user_roles as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy due_items_aal2 on public.due_items as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy notifications_aal2 on public.notifications as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy audit_log_aal2 on public.audit_log as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());

----------------------------------------------------------------------------
-- I1: Yalnızca aktif profili olan kullanıcılar kullanıcı/rol listesini görür
----------------------------------------------------------------------------

create or replace function public.is_active_user()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.profiles p where p.id = auth.uid() and p.active = true);
$$;

revoke execute on function public.is_active_user() from public, anon;
grant execute on function public.is_active_user() to authenticated, service_role;

drop policy profiles_select on public.profiles;
-- Pasif kullanıcı yalnızca kendi profilini görür (hesabının pasif olduğunu gösterebilmek için).
create policy profiles_select on public.profiles for select to authenticated
  using (public.is_active_user() or id = auth.uid());

drop policy roles_select on public.user_roles;
create policy roles_select on public.user_roles for select to authenticated
  using (public.is_active_user());

----------------------------------------------------------------------------
-- M5: Profil silinmez; admin pasifleştirir
----------------------------------------------------------------------------

revoke delete on public.profiles from authenticated;
drop policy profiles_admin_write on public.profiles;
create policy profiles_admin_insert on public.profiles for insert to authenticated
  with check (public.has_role('admin'));
create policy profiles_admin_update on public.profiles for update to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));

----------------------------------------------------------------------------
-- M3: "Bugün" her zaman Europe/Istanbul takvim günüdür (oturum saat diliminden bağımsız)
----------------------------------------------------------------------------

create or replace view public.due_items_status with (security_invoker = true) as
select d.*,
  case
    when d.state <> 'open' then 'closed'
    when d.due_date < (now() at time zone 'Europe/Istanbul')::date then 'overdue'
    when d.due_date = (now() at time zone 'Europe/Istanbul')::date then 'due_today'
    when d.due_date <= (now() at time zone 'Europe/Istanbul')::date + 7 then 'due_soon'
    else 'on_track'
  end as status
from public.due_items d;

revoke all on public.due_items_status from anon;

-- my_due_counts durumu due_items_status görünümünden okur; "bugün" görünümde sabitlenmiştir.
create or replace function public.my_due_counts()
returns table (status text, n bigint) language sql stable security invoker set search_path = public, pg_temp as $$
  select s.status, count(*) from public.due_items_status s
  where s.owner_id = auth.uid() and s.state = 'open'
  group by s.status;
$$;

revoke execute on function public.my_due_counts() from public, anon;
grant execute on function public.my_due_counts() to authenticated;
