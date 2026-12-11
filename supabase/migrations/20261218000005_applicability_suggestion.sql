-- AI-önerili uygulanabilirlik: ajan her madde için öneri + kısa gerekçe yazar (servis rolü); karar insanındır.
-- Öneri karar değildir: applicability, bir insan onaylayana (tek tek ya da toplu) kadar 'undetermined' kalır.

alter table public.requirements
  add column applicability_suggestion public.applicability,
  add column applicability_suggestion_note text,
  add column applicability_suggester text,
  add column applicability_suggested_at timestamptz,
  add column applicability_decided_by uuid references auth.users (id) on delete set null,
  add column applicability_decided_at timestamptz,
  add constraint requirements_applicability_suggestion_values
    check (applicability_suggestion is null or applicability_suggestion in ('applicable', 'not_applicable')),
  add constraint requirements_applicability_suggestion_note
    check (applicability_suggestion is null or nullif(btrim(applicability_suggestion_note), '') is not null),
  add constraint requirements_applicability_suggester
    check (applicability_suggestion is null or nullif(btrim(applicability_suggester), '') is not null);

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
    new.applicability_suggestion := null;
    new.applicability_suggestion_note := null;
    new.applicability_suggester := null;
    new.applicability_suggested_at := null;
    new.applicability_decided_by := null;
    new.applicability_decided_at := null;
    -- Karar insanındır: eklemeyle (servis rolü dahil) uygulanabilirlik kararı yazılamaz.
    new.applicability := 'undetermined';
    new.applicability_note := null;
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
      if rev_status = 'superseded'
         and (new.applicability_suggestion, new.applicability_suggestion_note, new.applicability_suggester)
             is distinct from (old.applicability_suggestion, old.applicability_suggestion_note, old.applicability_suggester) then
        raise exception 'Eski revizyonda uygulanabilirlik önerisi değiştirilemez' using errcode = '42501';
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

  if tg_op = 'UPDATE' then
    -- Uygulanabilirlik önerisi: metin değişirse geçersiz olur; aksi halde yalnız servis rolü yazar.
    if (new.ref, new.body, new.heading) is distinct from (old.ref, old.body, old.heading) then
      new.applicability_suggestion := null;
      new.applicability_suggestion_note := null;
      new.applicability_suggester := null;
      new.applicability_suggested_at := null;
    elsif (new.applicability_suggestion, new.applicability_suggestion_note, new.applicability_suggester)
          is distinct from (old.applicability_suggestion, old.applicability_suggestion_note, old.applicability_suggester) then
      if auth.uid() is not null then
        raise exception 'Uygulanabilirlik önerisi kullanıcı tarafından değiştirilemez' using errcode = '42501';
      end if;
      new.applicability_suggested_at := case when new.applicability_suggestion is null then null else now() end;
    else
      new.applicability_suggested_at := old.applicability_suggested_at;
    end if;

    -- Uygulanabilirlik kararı yalnızca insanındır; karar veren ve zaman sunucuda atanır.
    if (new.applicability, new.applicability_note) is distinct from (old.applicability, old.applicability_note) then
      if auth.uid() is null then
        raise exception 'Uygulanabilirlik kararı yalnızca oturum açmış bir kişi tarafından verilir' using errcode = '42501';
      end if;
      if new.applicability = 'undetermined' then
        new.applicability_decided_by := null;
        new.applicability_decided_at := null;
      else
        new.applicability_decided_by := auth.uid();
        new.applicability_decided_at := now();
      end if;
    else
      new.applicability_decided_by := old.applicability_decided_by;
      new.applicability_decided_at := old.applicability_decided_at;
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

revoke execute on function public.requirements_guard() from public, anon, authenticated, service_role;

-- Toplu onay: kullanıcının kendi RLS'siyle çalışır (SECURITY INVOKER); yalnız karar bekleyen ve önerisi olan satırlar.
-- İnsan kararı hiçbir zaman ezilmez. Önek eşleşmesinde LIKE joker karakterleri kaçırılır.
create or replace function public.accept_applicability_suggestions(p_revision_id uuid, p_ref_prefix text default null)
returns integer language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  n integer;
begin
  update public.requirements
     set applicability = applicability_suggestion,
         applicability_note = applicability_suggestion_note
   where revision_id = p_revision_id
     and applicability = 'undetermined'
     and verification <> 'rejected'
     and applicability_suggestion is not null
     and (p_ref_prefix is null
          or ref = p_ref_prefix
          or ref like replace(replace(replace(p_ref_prefix, '\', '\\'), '%', '\%'), '_', '\_') || '%' escape '\');
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.accept_applicability_suggestions_by_ids(p_revision_id uuid, p_ids uuid[])
returns integer language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  n integer;
begin
  update public.requirements
     set applicability = applicability_suggestion,
         applicability_note = applicability_suggestion_note
   where revision_id = p_revision_id
     and id = any (p_ids)
     and applicability = 'undetermined'
     and verification <> 'rejected'
     and applicability_suggestion is not null;
  get diagnostics n = row_count;
  return n;
end $$;

revoke execute on function public.accept_applicability_suggestions(uuid, text) from public, anon, authenticated, service_role;
revoke execute on function public.accept_applicability_suggestions_by_ids(uuid, uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.accept_applicability_suggestions(uuid, text) to authenticated;
grant execute on function public.accept_applicability_suggestions_by_ids(uuid, uuid[]) to authenticated;

-- Görünüm: mevcut sütunlar aynı; applicability_suggested ve suggested_not_applicable sona eklenir.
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
  count(q.id) filter (where q.second_check = 'mismatch') as second_mismatch,
  count(q.id) filter (where q.applicability = 'undetermined' and q.verification <> 'rejected' and q.applicability_suggestion is not null) as applicability_suggested,
  count(q.id) filter (where q.applicability = 'undetermined' and q.verification <> 'rejected' and q.applicability_suggestion = 'not_applicable') as suggested_not_applicable
from public.regulation_revisions rv
join public.regulations r on r.id = rv.regulation_id
join public.authorities a on a.id = r.authority_id
left join public.requirements q on q.revision_id = rv.id
group by rv.id, r.id, a.id;
