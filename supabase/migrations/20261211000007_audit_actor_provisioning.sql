-- I4: Audit kaydında oturum kimliği ve kullanıcı açma (provisioning).

----------------------------------------------------------------------------
-- audit_log: auth.uid() boş olduğunda (SQL Editor, service_role, pg_cron) da kim olduğu kalır.
--   db_role : değişikliği yapan etkin veritabanı rolü (SET ROLE varsa o, yoksa oturum açan rol)
--   jwt_role: istek JWT'sindeki rol (authenticated / service_role / boş)
--   aal     : istek JWT'sindeki doğrulama düzeyi (aal1 / aal2 / boş)
-- Değişmezlik tetikleyicileri (UPDATE/DELETE/TRUNCATE/doğrudan INSERT engeli) aynen geçerlidir.
----------------------------------------------------------------------------

alter table public.audit_log
  add column db_role text not null default current_user,
  add column jwt_role text,
  add column aal text;

create or replace function public.audit_trigger()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  row_data jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  -- SECURITY DEFINER current_user'ı fonksiyon sahibine çevirir; "role" ayarı (SET ROLE) ve
  -- session_user ise çağıran oturumu yansıtmaya devam eder.
  effective_role text := coalesce(nullif(current_setting('role', true), 'none'), session_user);
begin
  insert into public.audit_log (occurred_at, actor_id, table_name, record_id, action, old_data, new_data, db_role, jwt_role, aal)
  values (
    clock_timestamp(),
    auth.uid(),
    tg_table_name,
    coalesce(row_data->>'id', (row_data->>'user_id') || coalesce(':' || (row_data->>'role'), ''), '?'),
    tg_op,
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end,
    effective_role,
    auth.jwt()->>'role',
    auth.jwt()->>'aal'
  );
  return coalesce(new, old);
end $$;

revoke execute on function public.audit_trigger() from public, anon, authenticated, service_role;

----------------------------------------------------------------------------
-- Yeni auth kullanıcısı için PASİF profil. Admin profili aktifleştirir, rol ve yönetici atar.
----------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.profiles (id, full_name, email, active)
  values (
    new.id,
    coalesce(nullif(btrim(new.raw_user_meta_data->>'full_name'), ''), split_part(new.email, '@', 1)),
    new.email,
    false
  );
  return new;
end $$;

revoke execute on function public.handle_new_user() from public, anon, authenticated, service_role;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();
