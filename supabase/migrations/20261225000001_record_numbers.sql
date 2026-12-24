-- Yeni denetimler REP-QM-[Yıl]-[Sıra], yeni bulgular NCR-[Yıl]-[Sıra] numarası alır (P-QM-007 5.8(1), 5.8(3)).
-- Eski DNT- ve BLG- numaraları değişmez.

-- En az iki hane; lpad 100'den sonra rakam keseceği için kullanılmaz.
create or replace function public.record_seq(n integer)
returns text language sql immutable set search_path = public, pg_temp as $$
  select case when n < 10 then '0' || n else n::text end;
$$;
revoke execute on function public.record_seq(integer) from public, anon;
-- audits_guard çağıranın yetkisiyle çalışır (SECURITY INVOKER); çağıran bu saf yardımcıyı da çalıştırabilmelidir.
grant execute on function public.record_seq(integer) to authenticated, service_role;

create or replace function public.findings_before_insert()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  yr text := to_char(now() at time zone 'Europe/Istanbul', 'YYYY');
  seq integer;
  today date := public.istanbul_today();
  max_due date;
  req_regulation uuid;
  req_ref text;
begin
  -- Yıl içinde sıra numarası; eşzamanlı eklemeler için yıl bazında kilit.
  perform pg_advisory_xact_lock(hashtext('findings_number_' || yr));
  select coalesce(max(split_part(number, '-', 3)::int), 0) + 1 into seq
    from public.findings where number like 'NCR-' || yr || '-%';
  new.number := format('NCR-%s-%s', yr, public.record_seq(seq));

  new.notified_at := now();
  new.raised_by := auth.uid();
  new.status := 'acik';
  new.closed_at := null;
  new.closed_by := null;
  new.closure_note := null;

  max_due := public.finding_max_due(new.level, today);
  if new.level = 'gozlem' then
    if new.due_date is not null and new.due_date < today then
      raise exception 'Vade bugünden önce olamaz' using errcode = '23514';
    end if;
  elsif new.due_date is null then
    new.due_date := max_due;
  elsif new.due_date < today then
    raise exception 'Vade bugünden önce olamaz' using errcode = '23514';
  elsif new.due_date > max_due then
    raise exception 'Vade, seviyenin azami süresini (% gün) aşamaz', max_due - today using errcode = '23514';
  end if;
  new.original_due_date := new.due_date;

  -- Tekrar eden bulgu: aynı sahada, aynı mevzuat maddesine (revizyondan bağımsız) son 24 ayda açılmış önceki bulgu.
  new.repeat_of_id := null;
  if new.requirement_id is not null then
    select rv.regulation_id, q.ref into req_regulation, req_ref
      from public.requirements q join public.regulation_revisions rv on rv.id = q.revision_id
     where q.id = new.requirement_id;
    select f.id into new.repeat_of_id
      from public.findings f
      join public.requirements q on q.id = f.requirement_id
      join public.regulation_revisions rv on rv.id = q.revision_id
     where f.area_id = new.area_id
       and rv.regulation_id = req_regulation and q.ref = req_ref
       and f.notified_at >= now() - interval '24 months'
     order by f.notified_at desc
     limit 1;
  end if;
  return new;
end $$;

create or replace function public.audits_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  yr text := to_char(new.planned_date, 'YYYY'); -- rapor numarası denetimin planlandığı yılın sırasından gelir
  seq integer;
  area public.audit_areas;
  prog public.audit_programs;
begin
  select * into area from public.audit_areas where id = new.area_id;

  if tg_op = 'INSERT' then
    perform pg_advisory_xact_lock(hashtext('audits_number_' || yr));
    select coalesce(max(split_part(number, '-', 4)::int), 0) + 1 into seq
      from public.audits where number like 'REP-QM-' || yr || '-%';
    new.number := format('REP-QM-%s-%s', yr, public.record_seq(seq));
    new.status := 'planlandi';
    new.original_planned_date := new.planned_date;
    new.reschedule_reason := null;
    new.started_at := null; new.reported_at := null; new.report_summary := null; new.cancel_reason := null;
    if new.planned_date < public.istanbul_today() then
      raise exception 'Denetim geçmiş tarihe planlanamaz' using errcode = '23514';
    end if;
  else
    if new.number is distinct from old.number or new.original_planned_date is distinct from old.original_planned_date
       or new.program_id is distinct from old.program_id or new.area_id is distinct from old.area_id or new.type is distinct from old.type then
      raise exception 'Denetimin numarası, programı, sahası ve türü değiştirilemez' using errcode = '42501';
    end if;
    if old.status in ('raporlandi', 'iptal') and current_user in ('authenticated', 'anon') then
      raise exception 'Raporlanmış veya iptal edilmiş denetim değiştirilemez' using errcode = '42501';
    end if;
    -- 9(4): yapılamayan denetim en geç 3 ay içinde yeniden planlanır; gerekçe zorunlu.
    if new.planned_date is distinct from old.planned_date then
      if old.status <> 'planlandi' then
        raise exception 'Yalnız planlanmış denetimin tarihi değişir' using errcode = '23514';
      end if;
      if new.planned_date > (old.original_planned_date + interval '3 months')::date then
        raise exception 'Denetim ilk planlanan tarihten en çok 3 ay sonraya ertelenebilir (en geç %)',
          to_char((old.original_planned_date + interval '3 months')::date, 'DD.MM.YYYY') using errcode = '23514';
      end if;
      if new.planned_date < public.istanbul_today() then
        raise exception 'Denetim geçmiş tarihe planlanamaz' using errcode = '23514';
      end if;
      if nullif(btrim(new.reschedule_reason), '') is null or new.reschedule_reason is not distinct from old.reschedule_reason then
        raise exception 'Tarih değişikliği için gerekçe yazın' using errcode = '23514';
      end if;
    end if;
  end if;

  -- 9(7), 9(8): denetçi yetkili olmalı ve kendi idari sorumluluğundaki sahayı denetleyemez.
  if tg_op = 'INSERT' or new.lead_auditor_id is distinct from old.lead_auditor_id then
    if new.lead_auditor_id = area.manager_id then
      raise exception 'Denetçi kendi idari sorumluluğundaki sahayı denetleyemez (SHT-UYUMLULUK İZLEME 9(7))' using errcode = '23514';
    end if;
    if not exists (select 1 from public.auditor_authorizations z
                    where z.auditor_id = new.lead_auditor_id and z.area_id = new.area_id and z.active) then
      raise exception 'Baş denetçinin bu sahada denetçi yetkisi yok (SHT-UYUMLULUK İZLEME 9(8))' using errcode = '23514';
    end if;
  end if;

  if new.program_id is not null then
    select * into prog from public.audit_programs where id = new.program_id;
    if tg_op = 'INSERT' and (new.planned_date < prog.period_start or new.planned_date > prog.period_end) then
      raise exception 'Planlanan tarih program dönemi içinde olmalı' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
