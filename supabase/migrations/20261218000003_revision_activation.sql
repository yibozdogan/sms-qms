-- Yürürlüğe alma: draft -> current. Önceki current aynı işlemde superseded olur (iç güncelleme,
-- pg_trigger_depth() > 1). Kullanıcı superseded'e doğrudan geçiremez.
create or replace function public.regulation_revisions_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  pending_count integer;
  open_count integer;
  accepted_count integer;
begin
  if tg_op = 'INSERT' then
    if new.status <> 'draft' then
      raise exception 'Revizyon taslak olarak eklenir' using errcode = '42501';
    end if;
    new.activated_at := null;
    new.activated_by := null;
    return new;
  end if;

  if new.regulation_id is distinct from old.regulation_id then
    raise exception 'Revizyon başka mevzuata taşınamaz' using errcode = '42501';
  end if;
  if old.status <> 'draft'
     and (new.label, new.published_on, new.effective_on, new.source_path)
         is distinct from (old.label, old.published_on, old.effective_on, old.source_path) then
    raise exception 'Yürürlüğe alınmış revizyonun bilgileri değiştirilemez' using errcode = '42501';
  end if;

  if new.status is distinct from old.status then
    if old.status = 'draft' and new.status = 'current' then
      if auth.uid() is null then
        raise exception 'Revizyonu yalnızca oturum açmış bir kişi yürürlüğe alabilir' using errcode = '42501';
      end if;
      -- Eşzamanlı madde güncellemeleri sayımdan sonra ai_check'i sıfırlamasın diye maddeleri kilitle.
      perform 1 from public.requirements where revision_id = new.id for update;
      select count(*) filter (where ai_check = 'pending'),
             count(*) filter (where needs_human_review and verification = 'unverified'),
             count(*) filter (where verification = 'verified' or (ai_check = 'match' and verification <> 'rejected'))
        into pending_count, open_count, accepted_count
        from public.requirements where revision_id = new.id;
      if pending_count > 0 then
        raise exception 'Ajan kontrolü bitmemiş % madde var; revizyon yürürlüğe alınamaz', pending_count using errcode = '23514';
      end if;
      if open_count > 0 then
        raise exception 'İnsan incelemesi bekleyen % madde var; revizyon yürürlüğe alınamaz', open_count using errcode = '23514';
      end if;
      if accepted_count = 0 then
        raise exception 'Kabul edilmiş madde olmadan revizyon yürürlüğe alınamaz' using errcode = '23514';
      end if;
      update public.regulation_revisions set status = 'superseded'
       where regulation_id = new.regulation_id and status = 'current' and id <> new.id;
      new.activated_at := now();
      new.activated_by := auth.uid();
    elsif old.status = 'current' and new.status = 'superseded' and pg_trigger_depth() > 1 then
      new.activated_at := old.activated_at;
      new.activated_by := old.activated_by;
    else
      raise exception 'Geçersiz revizyon durum geçişi: % -> %', old.status, new.status using errcode = '42501';
    end if;
  else
    new.activated_at := old.activated_at;
    new.activated_by := old.activated_by;
  end if;
  return new;
end $$;

-- Mevzuatın önceki revizyonu varsa, değişen maddeler ve el kitabı eşlemeleri için gözden geçirme işi açılır.
create or replace function public.regulation_revision_activated()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  reg_code text;
  today date := (now() at time zone 'Europe/Istanbul')::date;
  opened integer;
begin
  if not (old.status = 'draft' and new.status = 'current') then
    return null;
  end if;
  if not exists (
    select 1 from public.regulation_revisions
     where regulation_id = new.regulation_id and status = 'superseded'
  ) then
    return null;
  end if;

  select code into reg_code from public.regulations where id = new.regulation_id;

  with holders as (
    select ur.user_id, ur.role
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where p.active and ur.role in ('compliance_manager', 'accountable_manager')
  )
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'regulation_review',
         format('%s %s yürürlüğe alındı: değişen maddeleri ve el kitabı eşlemelerini gözden geçirin', reg_code, new.label),
         'regulation_revisions', new.id, h.user_id, greatest(new.effective_on, today + 14)
  from holders h
  where h.role = case
    when exists (select 1 from holders where role = 'compliance_manager') then 'compliance_manager'::public.app_role
    else 'accountable_manager'::public.app_role
  end;
  get diagnostics opened = row_count;

  if opened = 0 then
    raise exception 'Gözden geçirme işini üstlenecek aktif uyum yöneticisi veya sorumlu müdür yok';
  end if;
  return null;
end $$;

create trigger regulation_revision_activated after update on public.regulation_revisions
  for each row execute function public.regulation_revision_activated();

revoke execute on function public.regulation_revisions_guard() from public, anon, authenticated, service_role;
revoke execute on function public.regulation_revision_activated() from public, anon, authenticated, service_role;
