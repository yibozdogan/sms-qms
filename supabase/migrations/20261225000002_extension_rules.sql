-- Ek süre kuralları (P-QM-007 5.9, 5.10(1)-(3)): Seviye 1'e verilmez; Seviye 2'ye ve süre verilmiş gözleme bir kez,
-- süre dolmadan, kabul edilmiş CAP ile ve ilk sürenin en fazla yarısı kadar verilir.
-- Otorite denetimi bulgularında denetleyen kuruluşun süresi geçerli olduğu için önceki kural sürer (5.9(4)).

-- İlk süre tebliğ gününden ilk vadeye kadardır; yarısı tam güne aşağı yuvarlanır.
create or replace function public.finding_extension_limit(p_original_due date, p_notified timestamptz)
returns date language sql immutable set search_path = public, pg_temp as $$
  select p_original_due + (p_original_due - (p_notified at time zone 'Europe/Istanbul')::date) / 2;
$$;
revoke execute on function public.finding_extension_limit(date, timestamptz) from public, anon;
grant execute on function public.finding_extension_limit(date, timestamptz) to authenticated, service_role;

create or replace function public.assert_extension_allowed(f public.findings)
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if f.level = 'seviye_1' then
    raise exception 'Seviye 1 bulguya ek süre verilmez (P-QM-007 5.10(1))' using errcode = '23514';
  end if;
  if f.due_date < public.istanbul_today() then
    raise exception 'Süresi dolmuş bulguya ek süre verilmez (P-QM-007 5.10(2))' using errcode = '23514';
  end if;
  if exists (select 1 from public.finding_extensions e where e.finding_id = f.id and e.decision = 'onaylandi') then
    raise exception 'Bu bulguya daha önce ek süre verildi; ikinci kez verilmez (P-QM-007 5.10(2))' using errcode = '23514';
  end if;
end $$;
revoke execute on function public.assert_extension_allowed(public.findings) from public, anon, authenticated, service_role;

create or replace function public.finding_extensions_before_insert()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  select * into f from public.findings where id = new.finding_id;
  if f.id is null or f.status = 'kapandi' then
    raise exception 'Ek süre yalnız açık bulgu için istenir' using errcode = '23514';
  end if;
  if f.due_date is null then
    raise exception 'Vadesi olmayan bulgu için ek süre istenmez' using errcode = '23514';
  end if;
  if f.source <> 'otorite_denetimi' then
    perform public.assert_extension_allowed(f);
    if new.requested_due_date > public.finding_extension_limit(f.original_due_date, f.notified_at) then
      raise exception 'Ek süre ilk sürenin yarısını aşamaz (en geç %)',
        to_char(public.finding_extension_limit(f.original_due_date, f.notified_at), 'DD.MM.YYYY') using errcode = '23514';
    end if;
  end if;
  if new.requested_due_date <= f.due_date then
    raise exception 'İstenen vade mevcut vadeden sonra olmalı' using errcode = '23514';
  end if;
  new.requested_by := auth.uid();
  new.previous_due_date := f.due_date;
  new.decision := 'bekliyor';
  new.decided_by := null;
  new.decided_at := null;
  new.decision_note := null;
  return new;
end $$;

create or replace function public.decide_extension(p_extension uuid, p_approve boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e public.finding_extensions;
  f public.findings;
  max_due date;
begin
  if not (public.is_cm_editor() or public.has_role('accountable_manager')) then
    raise exception 'Ek süre kararını uyum yöneticisi veya sorumlu müdür verir' using errcode = '42501';
  end if;
  select * into e from public.finding_extensions where id = p_extension for update;
  if e.id is null or e.decision <> 'bekliyor' then
    raise exception 'Karar bekleyen ek süre talebi yok' using errcode = '23514';
  end if;
  if e.requested_by = auth.uid() then
    raise exception 'Ek süre talebini talep eden kişi onaylayamaz' using errcode = '42501';
  end if;
  if not p_approve and nullif(btrim(p_note), '') is null then
    raise exception 'Ret gerekçesi zorunludur' using errcode = '23514';
  end if;
  select * into f from public.findings where id = e.finding_id for update;
  if f.status = 'kapandi' then
    raise exception 'Kapanmış bulgu için ek süre verilemez' using errcode = '23514';
  end if;
  if p_approve then
    if f.source = 'otorite_denetimi' then
      -- SHGM ve diğer dış denetimlerde süreyi denetleyen kuruluş belirler (P-QM-007 5.9(4)); üst sınır SHT-DENETİM 12(3).
      max_due := public.finding_max_due(f.level, public.istanbul_today());
    else
      perform public.assert_extension_allowed(f);
      if not exists (select 1 from public.corrective_actions c
                      where c.finding_id = f.id and c.status in ('onaylandi', 'uygulandi')) then
        raise exception 'Ek süre için önce CAP kabul edilmelidir (P-QM-007 5.10(2))' using errcode = '23514';
      end if;
      max_due := public.finding_extension_limit(f.original_due_date, f.notified_at);
    end if;
    if max_due is not null and e.requested_due_date > max_due then
      raise exception 'Yeni vade azami ek süreyi aşamaz (en geç %)', to_char(max_due, 'DD.MM.YYYY') using errcode = '23514';
    end if;
    if f.due_date is not null and e.requested_due_date <= f.due_date then
      raise exception 'Yeni vade mevcut vadeden sonra olmalı' using errcode = '23514';
    end if;
    update public.findings set due_date = e.requested_due_date where id = f.id;
  end if;
  update public.finding_extensions
     set decision = case when p_approve then 'onaylandi'::public.extension_decision else 'reddedildi'::public.extension_decision end,
         decided_by = auth.uid(), decided_at = now(), decision_note = nullif(btrim(p_note), '')
   where id = e.id;
end $$;
