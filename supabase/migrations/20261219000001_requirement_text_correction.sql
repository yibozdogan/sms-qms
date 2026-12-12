-- Yürürlükteki revizyonda denetim izli metin düzeltmesi. Mevzuat değişmediği, yalnız ayrıştırılmış metin hatalı olduğu
-- durumlar içindir: yeni revizyon açılmaz, revizyon durumu ve etkinleştirme bilgisi değişmez. Her düzeltilen madde
-- requirement_text_corrections'a (ve audit_log'a) eski/yeni metin ve gerekçeyle yazılır; düzeltilen maddenin ajan
-- kontrolleri, uygulanabilirlik önerisi ve insan kararı yeniden beklenir. Düzeltmeden sonra revizyon "yeniden kontrol"
-- durumundadır: servis rolü ajan sonuçlarını yürürlükteki revizyona yazabilir; kontroller bitince
-- close_correction_recheck kilidi yeniden kapatır.

create table public.requirement_text_corrections (
  id uuid primary key default gen_random_uuid(),
  requirement_id uuid not null references public.requirements(id),
  revision_id uuid not null references public.regulation_revisions(id),
  ref text not null,
  old_heading text,
  new_heading text,
  old_body text not null,
  new_body text not null check (btrim(new_body) <> ''),
  old_applicability public.applicability,
  old_applicability_note text,
  reason text not null check (btrim(reason) <> ''),
  corrected_by uuid references auth.users(id) on delete set null,
  corrected_at timestamptz not null default now(),
  recheck_closed_at timestamptz,
  check ((old_heading, old_body) is distinct from (new_heading, new_body))
);
create index requirement_text_corrections_requirement on public.requirement_text_corrections (requirement_id);
create index requirement_text_corrections_open on public.requirement_text_corrections (revision_id) where recheck_closed_at is null;

-- Okuma kütüphane tablolarıyla aynı; doğrudan yazma kimseye açık değil (yalnız aşağıdaki security definer fonksiyonlar).
alter table public.requirement_text_corrections enable row level security;
revoke all on public.requirement_text_corrections from public, anon, authenticated, service_role;
grant select on public.requirement_text_corrections to authenticated, service_role;
create policy requirement_text_corrections_select on public.requirement_text_corrections for select to authenticated using (true);
create policy requirement_text_corrections_aal2 on public.requirement_text_corrections as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy requirement_text_corrections_active on public.requirement_text_corrections as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
select public.enable_audit('public.requirement_text_corrections');

create or replace function public.requirements_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  rev_status public.revision_status;
  correcting boolean := false;
  rechecking boolean := false;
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
    if rev_status = 'current' then
      -- Metin düzeltmesi (correct_requirement_texts): aynı işlemde bu satır için birebir eşleşen düzeltme kaydı
      -- yazılmışsa başlık/gövde değişebilir. Kayıt tablosuna doğrudan yazma yetkisi kimsede yoktur.
      correcting := (new.body, new.heading) is distinct from (old.body, old.heading)
        and exists (
          select 1 from public.requirement_text_corrections c
           where c.requirement_id = new.id
             and c.corrected_at = now()
             and c.old_body = old.body and c.new_body = new.body
             and c.old_heading is not distinct from old.heading
             and c.new_heading is not distinct from new.heading);
      -- Düzeltmeden sonra yeniden kontrol açıkken ajan sonuçları (ve insan doğrulaması) yürürlükteki revizyona yazılabilir.
      rechecking := exists (
        select 1 from public.requirement_text_corrections c
         where c.revision_id = new.revision_id and c.recheck_closed_at is null);
    end if;
    if rev_status is distinct from 'draft' then
      if correcting then
        if (new.ref, new.parent_id, new.sort_order, new.predecessor_id)
           is distinct from (old.ref, old.parent_id, old.sort_order, old.predecessor_id) then
          raise exception 'Metin düzeltmesi yalnız başlık ve gövdeyi değiştirebilir' using errcode = '42501';
        end if;
      elsif (new.ref, new.body, new.heading, new.parent_id, new.sort_order, new.predecessor_id, new.change)
         is distinct from (old.ref, old.body, old.heading, old.parent_id, old.sort_order, old.predecessor_id, old.change) then
        raise exception 'Yürürlükteki veya eski revizyonun madde metni değiştirilemez' using errcode = '42501';
      end if;
      if not rechecking and (new.verification, new.verification_note, new.ai_check, new.ai_check_note, new.ai_checker, new.needs_human_review,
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
      if correcting then
        -- Düzeltilen yürürlükteki maddede insan kararı yeniden onay bekler (önceki karar düzeltme kaydında saklanır).
        new.applicability := 'undetermined';
        new.applicability_note := null;
      end if;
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
    if correcting then
      new.applicability_decided_by := null;
      new.applicability_decided_at := null;
    elsif (new.applicability, new.applicability_note) is distinct from (old.applicability, old.applicability_note) then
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

-- Düzeltme: dosyanın tüm maddeleri verilir (ref, heading, body, parent_ref). Madde kümesi ve üst maddeler veritabanıyla
-- birebir aynı olmalı; yalnız başlığı/gövdesi farklı olanlar düzeltilir. Döner: düzeltilen madde sayısı.
create or replace function public.correct_requirement_texts(p_revision_id uuid, p_reason text, p_requirements jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  rev_status public.revision_status;
  missing text;
  extra text;
  parent_diff text;
  n integer := 0;
  r record;
begin
  -- Servis rolü (oturumsuz) ya da kütüphane editörü; aynı ayrım requirements_guard'da da kullanılır.
  if auth.uid() is not null and not public.is_library_editor() then
    raise exception 'Metin düzeltmesi için kütüphane düzenleme yetkisi gerekir' using errcode = '42501';
  end if;
  if nullif(btrim(p_reason), '') is null then
    raise exception 'Düzeltme gerekçesi zorunlu' using errcode = '22023';
  end if;

  select status into rev_status from public.regulation_revisions where id = p_revision_id for update;
  if rev_status is null then
    raise exception 'Revizyon bulunamadı' using errcode = 'P0002';
  end if;
  if rev_status = 'draft' then
    raise exception 'Taslak revizyon düzeltilmez; npm run import:regulation -- <dosya.json> --replace kullanın' using errcode = '42501';
  end if;
  if rev_status <> 'current' then
    raise exception 'Yalnız yürürlükteki revizyonun metni düzeltilebilir (revizyon: %)', rev_status using errcode = '42501';
  end if;
  if jsonb_typeof(p_requirements) is distinct from 'array' then
    raise exception 'Maddeler bir JSON listesi olmalı' using errcode = '22023';
  end if;

  if exists (select 1 from jsonb_array_elements(p_requirements) e
              where jsonb_typeof(e) <> 'object' or nullif(btrim(e->>'ref'), '') is null or nullif(btrim(e->>'body'), '') is null) then
    raise exception 'Her maddenin ref ve gövdesi olmalı' using errcode = '23514';
  end if;
  if (select count(*) <> count(distinct e->>'ref') from jsonb_array_elements(p_requirements) e) then
    raise exception 'Dosyada aynı madde birden çok kez var' using errcode = '23514';
  end if;

  select string_agg(q.ref, ', ' order by q.sort_order) into missing
    from public.requirements q
   where q.revision_id = p_revision_id and not exists (select 1 from jsonb_to_recordset(p_requirements) as i(ref text, heading text, body text, parent_ref text) where i.ref = q.ref);
  select string_agg(i.ref, ', ' order by i.ref) into extra
    from jsonb_to_recordset(p_requirements) as i(ref text, heading text, body text, parent_ref text)
   where not exists (select 1 from public.requirements q where q.revision_id = p_revision_id and q.ref = i.ref);
  if missing is not null or extra is not null then
    raise exception 'Madde kümesi aynı olmalı (eksik: %; fazla: %)', coalesce(missing, '-'), coalesce(extra, '-') using errcode = '23514';
  end if;

  select string_agg(q.ref, ', ' order by q.sort_order) into parent_diff
    from public.requirements q
    join jsonb_to_recordset(p_requirements) as i(ref text, heading text, body text, parent_ref text) on i.ref = q.ref
    left join public.requirements p on p.id = q.parent_id
   where q.revision_id = p_revision_id and p.ref is distinct from i.parent_ref;
  if parent_diff is not null then
    raise exception 'Üst madde değişemez: %', parent_diff using errcode = '23514';
  end if;

  for r in
    select q.id, q.ref, q.heading, q.body, q.applicability, q.applicability_note, q.predecessor_id,
           i.heading as new_heading, i.body as new_body
      from public.requirements q
      join jsonb_to_recordset(p_requirements) as i(ref text, heading text, body text, parent_ref text) on i.ref = q.ref
     where q.revision_id = p_revision_id
       and (q.heading, q.body) is distinct from (i.heading, i.body)
     order by q.sort_order
     for update of q
  loop
    insert into public.requirement_text_corrections
      (requirement_id, revision_id, ref, old_heading, new_heading, old_body, new_body, old_applicability, old_applicability_note, reason, corrected_by)
    values
      (r.id, p_revision_id, r.ref, r.heading, r.new_heading, r.body, r.new_body, r.applicability, r.applicability_note, btrim(p_reason), auth.uid());

    -- Önceki revizyona göre değişiklik türü yeni metinle yeniden hesaplanır (planRequirements ile aynı kural).
    update public.requirements q
       set heading = r.new_heading,
           body = r.new_body,
           change = case
             when r.predecessor_id is null then 'new'::public.requirement_change
             when (select btrim(regexp_replace(p.body, '\s+', ' ', 'g')) from public.requirements p where p.id = r.predecessor_id)
                  = btrim(regexp_replace(r.new_body, '\s+', ' ', 'g')) then 'unchanged'::public.requirement_change
             else 'modified'::public.requirement_change
           end
     where q.id = r.id;
    n := n + 1;
  end loop;

  return n;
end $$;

-- Yeniden kontrolü kapatır: ajan kontrolü bekleyen ve açık inceleme kalmadıysa revizyonun açık düzeltmeleri kapanır
-- ve yürürlükteki revizyonun doğrulama alanları yeniden kilitlenir. Döner: yeniden kontrol kapalı mı.
create or replace function public.close_correction_recheck(p_revision_id uuid)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare
  open_count integer;
begin
  if auth.uid() is not null then
    raise exception 'Yeniden kontrolü yalnız servis rolü kapatır' using errcode = '42501';
  end if;
  perform 1 from public.regulation_revisions where id = p_revision_id for update;
  select count(*) into open_count
    from public.requirements q
   where q.revision_id = p_revision_id
     and (q.ai_check = 'pending'
          or (q.needs_human_review and q.verification = 'unverified'
              and not (q.ai_check = 'match' and q.second_check is not distinct from 'match')));
  if open_count > 0 then
    return false;
  end if;
  update public.requirement_text_corrections set recheck_closed_at = now()
   where revision_id = p_revision_id and recheck_closed_at is null;
  return true;
end $$;

revoke execute on function public.correct_requirement_texts(uuid, text, jsonb) from public, anon, authenticated, service_role;
revoke execute on function public.close_correction_recheck(uuid) from public, anon, authenticated, service_role;
grant execute on function public.correct_requirement_texts(uuid, text, jsonb) to authenticated, service_role;
grant execute on function public.close_correction_recheck(uuid) to service_role;
