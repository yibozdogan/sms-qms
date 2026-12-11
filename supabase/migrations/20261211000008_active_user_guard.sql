-- Pasif kullanıcı canlı bir aal2 oturumu taşısa bile kendi vadeli iş/bildirimlerine erişemez.
create policy due_items_active on public.due_items as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
create policy notifications_active on public.notifications as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());

-- E-postasız auth kullanıcısı profil eklemeyi atlar (profiles.email zorunlu); çakışmada sessizce geçer.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.email is null then
    return new;
  end if;
  insert into public.profiles (id, full_name, email, active)
  values (
    new.id,
    coalesce(nullif(btrim(new.raw_user_meta_data->>'full_name'), ''), split_part(new.email, '@', 1)),
    new.email,
    false
  )
  on conflict (id) do nothing;
  return new;
end $$;

revoke execute on function public.handle_new_user() from public, anon, authenticated, service_role;

-- PG17+ MAINTAIN yetkisi (VACUUM/ANALYZE/REINDEX...) anon/authenticated için kapalı tutulur.
do $$
begin
  if current_setting('server_version_num')::int >= 170000 then
    execute 'revoke maintain on all tables in schema public from anon, authenticated';
    execute 'alter default privileges in schema public revoke maintain on tables from anon, authenticated';
  end if;
end $$;
