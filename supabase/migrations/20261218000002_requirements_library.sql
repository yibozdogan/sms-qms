-- Plan 2: Gereklilik kütüphanesi. Otorite -> Mevzuat -> Revizyon -> Madde.
-- Otoriteden bağımsızdır: Faz 2'de EASA/San Marino/OTAR eklemek yalnızca veri girişidir.

create type public.regulation_kind as enum ('yonetmelik', 'talimat', 'genelge', 'diger');
create type public.regulation_phase as enum ('faz_1a', 'faz_1b', 'faz_2', 'kapsam_disi');
create type public.revision_status as enum ('draft', 'current', 'superseded');
create type public.verification_status as enum ('unverified', 'verified', 'rejected');
create type public.ai_check_status as enum ('pending', 'match', 'mismatch');
create type public.applicability as enum ('undetermined', 'applicable', 'not_applicable');
create type public.requirement_change as enum ('new', 'modified', 'unchanged');

create table public.authorities (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9-]+$'),
  name text not null check (btrim(name) <> ''),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.regulations (
  id uuid primary key default gen_random_uuid(),
  authority_id uuid not null references public.authorities(id),
  code text not null check (btrim(code) <> ''),
  title text not null check (btrim(title) <> ''),
  kind public.regulation_kind not null,
  phase public.regulation_phase not null,
  applicability public.applicability not null default 'undetermined',
  applicability_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (authority_id, code),
  check (applicability <> 'not_applicable' or nullif(btrim(applicability_note), '') is not null)
);

create table public.regulation_revisions (
  id uuid primary key default gen_random_uuid(),
  regulation_id uuid not null references public.regulations(id),
  label text not null check (btrim(label) <> ''),
  published_on date,
  effective_on date not null,
  source_path text not null check (source_path like '/A000_Aeroglobe/10_Mevzuat/%'),
  status public.revision_status not null default 'draft',
  activated_at timestamptz,
  activated_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (regulation_id, label)
);
create unique index regulation_revisions_one_current
  on public.regulation_revisions (regulation_id) where status = 'current';

create table public.requirements (
  id uuid primary key default gen_random_uuid(),
  revision_id uuid not null references public.regulation_revisions(id),
  parent_id uuid references public.requirements(id),
  ref text not null check (btrim(ref) <> ''),
  sort_order integer not null check (sort_order > 0),
  heading text,
  body text not null check (btrim(body) <> ''),
  predecessor_id uuid references public.requirements(id),
  change public.requirement_change not null default 'new',
  verification public.verification_status not null default 'unverified',
  verification_note text,
  verified_by uuid references public.profiles(id),
  verified_at timestamptz,
  ai_check public.ai_check_status not null default 'pending',
  ai_check_note text,
  ai_checker text,
  ai_checked_at timestamptz,
  needs_human_review boolean not null default false,
  applicability public.applicability not null default 'undetermined',
  applicability_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (revision_id, ref),
  unique (revision_id, sort_order),
  check ((predecessor_id is null) = (change = 'new')),
  check (verification <> 'rejected' or nullif(btrim(verification_note), '') is not null),
  check (ai_check <> 'mismatch' or nullif(btrim(ai_check_note), '') is not null),
  check (ai_check = 'pending' or nullif(btrim(ai_checker), '') is not null),
  check (applicability <> 'not_applicable' or nullif(btrim(applicability_note), '') is not null)
);
create index requirements_revision_order on public.requirements (revision_id, sort_order);

-- Kütüphane düzenleyicisi: aktif + aal2 admin, sorumlu müdür veya uyum yöneticisi.
create or replace function public.is_library_editor()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.has_role('admin') or public.has_role('accountable_manager') or public.has_role('compliance_manager');
$$;
revoke execute on function public.is_library_editor() from public, anon, authenticated, service_role;
grant execute on function public.is_library_editor() to authenticated;

-- Madde kuralları: taslak dışına ekleme yok, yürürlükteki metin ve doğrulama kilitli, ajan kontrolünü yalnız servis
-- rolü (oturumsuz) yazar, insan doğrulamasını yalnız oturum açmış kişi yapar, metin değişirse her iki kontrol sıfırlanır,
-- üst madde aynı revizyonda, önceki madde aynı mevzuatın başka revizyonunda.
create or replace function public.requirements_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  rev_status public.revision_status;
begin
  -- FOR SHARE etkinleştirmenin satır kilidiyle çakışır: yürürlüğe alma sürmekte olan madde yazımlarını bekler, sonraki yazarlar yeni durumu görür.
  select status into rev_status from public.regulation_revisions where id = new.revision_id for share;

  if tg_op = 'INSERT' then
    if rev_status is distinct from 'draft' then
      raise exception 'Yalnızca taslak revizyona madde eklenebilir' using errcode = '42501';
    end if;
    new.verification := 'unverified';
    new.verification_note := null;
    new.verified_by := null;
    new.verified_at := null;
    new.ai_check := 'pending';
    new.ai_check_note := null;
    new.ai_checker := null;
    new.ai_checked_at := null;
    new.needs_human_review := false;
  else
    if new.revision_id is distinct from old.revision_id then
      raise exception 'Madde başka revizyona taşınamaz' using errcode = '42501';
    end if;
    if rev_status is distinct from 'draft' then
      if (new.ref, new.body, new.heading, new.parent_id, new.sort_order, new.predecessor_id, new.change)
         is distinct from (old.ref, old.body, old.heading, old.parent_id, old.sort_order, old.predecessor_id, old.change) then
        raise exception 'Yürürlükteki veya eski revizyonun madde metni değiştirilemez' using errcode = '42501';
      end if;
      if (new.verification, new.verification_note, new.ai_check, new.ai_check_note, new.ai_checker, new.needs_human_review)
         is distinct from (old.verification, old.verification_note, old.ai_check, old.ai_check_note, old.ai_checker, old.needs_human_review) then
        raise exception 'Yürürlüğe alınmış revizyonda doğrulama değiştirilemez' using errcode = '42501';
      end if;
      if rev_status = 'superseded'
         and (new.applicability, new.applicability_note) is distinct from (old.applicability, old.applicability_note) then
        raise exception 'Eski revizyonda uygulanabilirlik değiştirilemez' using errcode = '42501';
      end if;
    end if;

    if (new.ref, new.body, new.heading) is distinct from (old.ref, old.body, old.heading) then
      -- Metin değişti: ajan kontrolü ve insan doğrulaması yeniden yapılır.
      new.verification := 'unverified';
      new.verification_note := null;
      new.verified_by := null;
      new.verified_at := null;
      new.ai_check := 'pending';
      new.ai_check_note := null;
      new.ai_checker := null;
      new.ai_checked_at := null;
      new.needs_human_review := false;
    else
      if (new.ai_check, new.ai_check_note, new.ai_checker, new.needs_human_review)
         is distinct from (old.ai_check, old.ai_check_note, old.ai_checker, old.needs_human_review) then
        if auth.uid() is not null then
          raise exception 'Ajan kontrolü kullanıcı tarafından değiştirilemez' using errcode = '42501';
        end if;
        if new.ai_check = 'mismatch' then
          new.needs_human_review := true;
        end if;
      end if;
      if new.ai_check is distinct from old.ai_check then
        new.ai_checked_at := case when new.ai_check = 'pending' then null else now() end;
      else
        new.ai_checked_at := old.ai_checked_at;
      end if;

      if new.verification is distinct from old.verification then
        if new.verification = 'unverified' then
          new.verified_by := null;
          new.verified_at := null;
        else
          if auth.uid() is null then
            raise exception 'Madde yalnızca oturum açmış bir kişi tarafından doğrulanabilir' using errcode = '42501';
          end if;
          new.verified_by := auth.uid();
          new.verified_at := now();
        end if;
      else
        new.verified_by := old.verified_by;
        new.verified_at := old.verified_at;
      end if;
    end if;
  end if;

  if new.parent_id is not null and not exists (
    select 1 from public.requirements p where p.id = new.parent_id and p.revision_id = new.revision_id
  ) then
    raise exception 'Üst madde aynı revizyonda olmalı' using errcode = '23514';
  end if;

  if new.predecessor_id is not null and not exists (
    select 1
    from public.requirements p
    join public.regulation_revisions pr on pr.id = p.revision_id
    join public.regulation_revisions nr on nr.id = new.revision_id
    where p.id = new.predecessor_id and pr.regulation_id = nr.regulation_id and pr.id <> nr.id
  ) then
    raise exception 'Önceki madde aynı mevzuatın başka bir revizyonunda olmalı' using errcode = '23514';
  end if;

  return new;
end $$;

create trigger requirements_guard before insert or update on public.requirements
  for each row execute function public.requirements_guard();

-- Silme yalnız taslakta (servis rolüyle yeniden içe aktarma); authenticated zaten DELETE yetkisi taşımaz.
create or replace function public.requirements_delete_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if (select status from public.regulation_revisions where id = old.revision_id) is distinct from 'draft' then
    raise exception 'Yürürlüğe alınmış revizyonun maddesi silinemez' using errcode = '42501';
  end if;
  return old;
end $$;

create trigger requirements_delete_guard before delete on public.requirements
  for each row execute function public.requirements_delete_guard();

-- Revizyon kuralları (yürürlüğe alma geçişi 20261218000003'te tamamlanır).
create or replace function public.regulation_revisions_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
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
    raise exception 'Geçersiz revizyon durum geçişi: % -> %', old.status, new.status using errcode = '42501';
  end if;
  new.activated_at := old.activated_at;
  new.activated_by := old.activated_by;
  return new;
end $$;

create trigger regulation_revisions_guard before insert or update on public.regulation_revisions
  for each row execute function public.regulation_revisions_guard();

revoke execute on function public.requirements_guard() from public, anon, authenticated, service_role;
revoke execute on function public.requirements_delete_guard() from public, anon, authenticated, service_role;
revoke execute on function public.regulation_revisions_guard() from public, anon, authenticated, service_role;

-- Yetkiler, RLS, zaman damgası ve audit: dört tablo için aynı kurallar.
do $$
declare
  t text;
begin
  foreach t in array array['authorities', 'regulations', 'regulation_revisions', 'requirements'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke delete, truncate on public.%I from authenticated', t);
    execute format('create policy %I on public.%I for select to authenticated using (true)', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (public.is_library_editor())', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (public.is_library_editor()) with check (public.is_library_editor())', t || '_update', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2())', t || '_aal2', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user())', t || '_active', t);
    perform public.enable_server_timestamps(format('public.%I', t)::regclass);
    perform public.enable_audit(format('public.%I', t)::regclass);
  end loop;
end $$;

-- Ekrandaki tüm sayaçlar buradan gelir (spec sabit kural 4).
create view public.regulation_revision_stats with (security_invoker = true) as
select
  rv.id as revision_id,
  rv.regulation_id,
  a.code as authority_code,
  r.code,
  r.title,
  r.kind,
  r.phase,
  r.applicability as regulation_applicability,
  rv.label,
  rv.status,
  rv.published_on,
  rv.effective_on,
  rv.source_path,
  count(q.id) as total,
  count(q.id) filter (where q.verification = 'verified') as verified,
  count(q.id) filter (where q.verification = 'unverified') as unverified,
  count(q.id) filter (where q.verification = 'rejected') as rejected,
  count(q.id) filter (where q.ai_check = 'pending') as ai_pending,
  count(q.id) filter (where q.ai_check = 'match') as ai_match,
  count(q.id) filter (where q.ai_check = 'mismatch') as ai_mismatch,
  count(q.id) filter (where q.needs_human_review) as review_required,
  count(q.id) filter (where q.needs_human_review and q.verification = 'unverified') as review_open,
  count(q.id) filter (where q.verification = 'verified'
                        or (q.ai_check = 'match' and q.verification <> 'rejected')) as accepted,
  count(q.id) filter (where (q.verification = 'verified' or (q.ai_check = 'match' and q.verification <> 'rejected'))
                        and q.applicability = 'applicable') as applicable,
  count(q.id) filter (where (q.verification = 'verified' or (q.ai_check = 'match' and q.verification <> 'rejected'))
                        and q.applicability = 'undetermined') as applicability_open,
  count(q.id) filter (where q.change = 'new') as added,
  count(q.id) filter (where q.change = 'modified') as modified
from public.regulation_revisions rv
join public.regulations r on r.id = rv.regulation_id
join public.authorities a on a.id = r.authority_id
left join public.requirements q on q.revision_id = rv.id
group by rv.id, r.id, a.id;

revoke all on public.regulation_revision_stats from anon;
