-- Plan 2 eki: örneklem maddeleri insan yerine ikinci bağımsız ajanla kontrol edilir; insan yalnızca revizyonu
-- yürürlüğe alır. Bir inceleme kapalıdır: verification <> 'unverified' VEYA (ai_check = 'match' ve second_check is not distinct from 'match').

alter table public.requirements
  add column second_check public.ai_check_status,
  add column second_check_note text,
  add column second_checker text,
  add column second_checked_at timestamptz,
  add constraint requirements_second_check_values check (second_check is null or second_check in ('match', 'mismatch')),
  add constraint requirements_second_check_note check (second_check is distinct from 'mismatch' or nullif(btrim(second_check_note), '') is not null),
  add constraint requirements_second_checker check (second_check is null or nullif(btrim(second_checker), '') is not null);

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
    new.second_check := null;
    new.second_check_note := null;
    new.second_checker := null;
    new.second_checked_at := null;
  else
    if new.revision_id is distinct from old.revision_id then
      raise exception 'Madde başka revizyona taşınamaz' using errcode = '42501';
    end if;
    if rev_status is distinct from 'draft' then
      if (new.ref, new.body, new.heading, new.parent_id, new.sort_order, new.predecessor_id, new.change)
         is distinct from (old.ref, old.body, old.heading, old.parent_id, old.sort_order, old.predecessor_id, old.change) then
        raise exception 'Yürürlükteki veya eski revizyonun madde metni değiştirilemez' using errcode = '42501';
      end if;
      if (new.verification, new.verification_note, new.ai_check, new.ai_check_note, new.ai_checker, new.needs_human_review,
          new.second_check, new.second_check_note, new.second_checker)
         is distinct from (old.verification, old.verification_note, old.ai_check, old.ai_check_note, old.ai_checker, old.needs_human_review,
          old.second_check, old.second_check_note, old.second_checker) then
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
      new.second_check := null;
      new.second_check_note := null;
      new.second_checker := null;
      new.second_checked_at := null;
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

      -- İkinci ajan kontrolü: yalnız servis rolü, yalnız insan incelemesi gereken satırda; ilk ajan kontrolü
      -- yeniden yazılırsa (ai_check ya da needs_human_review değişirse) ikinci kontrol geçersiz olur.
      if (new.ai_check, new.ai_check_note, new.ai_checker, new.needs_human_review)
         is distinct from (old.ai_check, old.ai_check_note, old.ai_checker, old.needs_human_review) then
        new.second_check := null;
        new.second_check_note := null;
        new.second_checker := null;
        new.second_checked_at := null;
      elsif (new.second_check, new.second_check_note, new.second_checker, new.second_checked_at)
            is distinct from (old.second_check, old.second_check_note, old.second_checker, old.second_checked_at) then
        if auth.uid() is not null then
          raise exception 'İkinci ajan kontrolü kullanıcı tarafından değiştirilemez' using errcode = '42501';
        end if;
        if new.second_check is not null and not new.needs_human_review then
          raise exception 'İkinci ajan kontrolü yalnızca insan incelemesi gereken maddeye yazılır' using errcode = '23514';
        end if;
        if new.second_check is distinct from old.second_check then
          new.second_checked_at := case when new.second_check is null then null else now() end;
        else
          new.second_checked_at := old.second_checked_at;
        end if;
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


-- Yürürlüğe alma: açık inceleme sayımı kapalı-inceleme kuralına göre (insan doğrulaması ya da iki ajan uyumu).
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
             count(*) filter (where needs_human_review and verification = 'unverified'
                                and not (ai_check = 'match' and second_check is not distinct from 'match')),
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

revoke execute on function public.requirements_guard() from public, anon, authenticated, service_role;
revoke execute on function public.regulation_revisions_guard() from public, anon, authenticated, service_role;

-- Görünüm: review_open yeni kurala göre; second_checked ve second_mismatch sona eklenir (mevcut sütunlar aynı).
create or replace view public.regulation_revision_stats with (security_invoker = true) as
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
  count(q.id) filter (where q.needs_human_review and q.verification = 'unverified'
                        and not (q.ai_check = 'match' and q.second_check is not distinct from 'match')) as review_open,
  count(q.id) filter (where q.verification = 'verified'
                        or (q.ai_check = 'match' and q.verification <> 'rejected')) as accepted,
  count(q.id) filter (where (q.verification = 'verified' or (q.ai_check = 'match' and q.verification <> 'rejected'))
                        and q.applicability = 'applicable') as applicable,
  count(q.id) filter (where (q.verification = 'verified' or (q.ai_check = 'match' and q.verification <> 'rejected'))
                        and q.applicability = 'undetermined') as applicability_open,
  count(q.id) filter (where q.change = 'new') as added,
  count(q.id) filter (where q.change = 'modified') as modified,
  count(q.id) filter (where q.second_check is not null) as second_checked,
  count(q.id) filter (where q.second_check = 'mismatch') as second_mismatch
from public.regulation_revisions rv
join public.regulations r on r.id = rv.regulation_id
join public.authorities a on a.id = r.authority_id
left join public.requirements q on q.revision_id = rv.id
group by rv.id, r.id, a.id;
