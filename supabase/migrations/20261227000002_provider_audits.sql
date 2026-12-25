-- Denetimlerin hizmet kaydına bağlanması: yöntem, aralık, planlama ve iptal kuralları (tasarım Bölüm 7).

create type public.audit_purpose as enum ('ilk', 'periyodik', 'plansiz', 'takip');

alter table public.audits
  add column provider_service_id uuid references public.provider_services(id),
  add column purpose public.audit_purpose,
  add column method public.provider_evaluation_method check (method <> 'rapor'),
  add column unscheduled_reason text check (unscheduled_reason in ('emniyet', 'tekrar', 'onay_degisikligi', 'yeni_ucak_yetki', 'shgm_itirazi')),
  add column performed_on date,
  add column cancel_code text check (cancel_code in ('sozlesme_iptali', 'surec_kaldirildi', 'mucbir_sebep')),
  add constraint audits_provider_fields check (
    (provider_service_id is null and purpose is null and method is null and unscheduled_reason is null)
    or (provider_service_id is not null and purpose is not null and method is not null and (purpose = 'plansiz') = (unscheduled_reason is not null)));
-- Sağlayıcının planlı denetimi, o tarihi kapsayan onaylı program yoksa programsız da planlanabilir.
alter table public.audits drop constraint audits_check;
alter table public.audits add constraint audits_check check (type <> 'planli' or program_id is not null or provider_service_id is not null);
-- Sağlayıcı denetimi yalnız modülün işlemleriyle değişir; doğrudan güncelleme iç denetimle sınırlıdır.
drop policy audits_update on public.audits;
create policy audits_update on public.audits for update to authenticated
  using (public.is_cm_editor() and provider_service_id is null) with check (public.is_cm_editor() and provider_service_id is null);
create index audits_provider on public.audits (provider_service_id, status);
create unique index audits_one_periodic on public.audits (provider_service_id)
  where purpose in ('ilk', 'periyodik') and status not in ('raporlandi', 'iptal');

-- 24 aya uzatma yalnız dayandığı son denetim için geçerlidir; yeni denetim raporlanınca kendiliğinden düşer.
alter table public.provider_services
  add column interval_audit_id uuid references public.audits(id),
  add column interval_reason text,
  add column interval_extended_by uuid references public.profiles(id),
  add constraint provider_services_interval check (interval_audit_id is null or nullif(btrim(interval_reason), '') is not null);

-- Statü kararının dayandığı denetim; sistem öncesi değerlendirmede boştur.
alter table public.provider_status_events add column audit_id uuid references public.audits(id);

----------------------------------------------------------------------------
-- Hesaplar
----------------------------------------------------------------------------

-- Kaydı görebilen veya o sağlayıcının denetimine atanmış baş denetçi; oturumsuz çağrı (günlük kural) serbesttir.
-- Onaylı listedeki hizmet numarasını bilen personel bulgu veya denetim bilgisi öğrenemez.
create or replace function public.can_query_provider_service(p_service uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select auth.uid() is null or public.can_see_provider_service(p_service) or (public.is_aal2() and public.is_active_user()
    and exists (select 1 from public.audits a where a.provider_service_id = p_service and a.lead_auditor_id = auth.uid()));
$$;
revoke execute on function public.can_query_provider_service(uuid) from public, anon, authenticated, service_role;

-- Denetimi gören kişi (ör. baş denetçi) firmanın yalnız kimlik bilgisini alır; sözleşme ve statü açılmaz.
create or replace function public.audit_provider(p_audit uuid)
returns table (service_id uuid, provider_id uuid, name text, country text, city text, station text, service_type public.provider_service_type,
               scope text, approval_state public.provider_approval_state, tier integer)
language sql stable security definer set search_path = public, pg_temp as $$
  select s.id, p.id, p.name, p.country, p.city, s.station, s.service_type, s.scope, s.approval_state, s.tier
    from public.audits a join public.provider_services s on s.id = a.provider_service_id join public.service_providers p on p.id = s.provider_id
   where a.id = p_audit and public.is_aal2() and public.is_active_user() and public.can_see_audit(a.id);
$$;

-- Hizmetin sıradaki denetimi en geç ne zaman yapılmalı? Aday ve kapalı kayıtta boştur.
-- Hiç yerinde/canlı denetim görmemiş Koşullu kayıtta hizmet başlangıcından 12 ay (5.3(4), K2); sonra son denetimden 12 ay, uzatılmışsa 24 ay (5.6(2)).
create or replace function public.provider_audit_due(p_service uuid)
returns date language sql stable security definer set search_path = public, pg_temp as $$
  with s as (select * from public.provider_services where id = p_service and status in ('onayli', 'kosullu', 'askida') and public.can_query_provider_service(id)),
  done_ as (
    select a.id, a.performed_on as d, a.method from public.audits a
     where a.provider_service_id = p_service and a.status = 'raporlandi' and a.purpose in ('ilk', 'periyodik')
    union all
    -- Sistem öncesi değerlendirme: statü kararına elle girilmiştir, bağlı denetimi yoktur.
    select null, e.evaluated_on, e.evaluation_method from public.provider_status_events e
     where e.service_id = p_service and e.evaluated_on is not null and e.audit_id is null and e.new_status is not null and e.evaluation_method <> 'rapor'),
  last_ as (select * from done_ order by d desc limit 1)
  select case
      when s.status = 'kosullu' and s.approval_state = 'otorite_onayli' and not exists (select 1 from done_ where method in ('yerinde', 'uzaktan'))
        then (coalesce(s.service_started_on, l.d) + interval '12 months')::date
      else (l.d + case when s.interval_audit_id = l.id then interval '24 months' else interval '12 months' end)::date end
    from s left join last_ l on true;
$$;

-- Uygun olmayan yöntemin nedeni; uygunsa null. Ekran ve kayıt aynı kuralı kullanır (5.3(3)-(4), 5.6(3)-(4)).
create or replace function public.provider_audit_method_error(p_service uuid, p_purpose public.audit_purpose, p_method public.provider_evaluation_method)
returns text language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services;
  last_audit uuid;
begin
  if not public.can_query_provider_service(p_service) then
    raise exception 'Bu işlem için yetkiniz yok' using errcode = '42501';
  end if;
  select * into s from public.provider_services where id = p_service;
  if p_method <> 'yazili' then return null; end if;
  if s.approval_state = 'onaysiz' then
    return 'Onaysız sağlayıcıda yazılı denetim yapılmaz (P-QM-013 5.3(3), 5.6(4))';
  end if;
  if p_purpose <> 'periyodik' then return null; end if;
  if s.status is distinct from 'onayli' then
    return 'Onaylı statü için yerinde veya canlı görüntülü denetim gerekir (P-QM-013 5.3(4))';
  end if;
  if exists (select 1 from public.findings f where f.provider_service_id = s.id and f.status <> 'kapandi') then
    return 'Açık bulgu varken yazılı denetim yapılmaz (P-QM-013 5.6(3))';
  end if;
  select a.id into last_audit from public.audits a where a.provider_service_id = s.id and a.status = 'raporlandi' order by a.performed_on desc, a.reported_at desc limit 1;
  if exists (select 1 from public.findings f where f.audit_id = last_audit and f.level = 'seviye_1') then
    return 'Son denetimde Seviye 1 bulgu çıktığı için yazılı denetim yapılmaz (P-QM-013 5.6(3))';
  end if;
  if (select a.method from public.audits a where a.provider_service_id = s.id and a.status = 'raporlandi' and a.purpose = 'periyodik'
       order by a.performed_on desc, a.reported_at desc limit 1) = 'yazili' then
    return 'İki dönem üst üste yazılı denetim yapılmaz (P-QM-013 5.6(3))';
  end if;
  return null;
end $$;

----------------------------------------------------------------------------
-- Denetim kuralları: ortak denetim tetikleyicisinden (audits_guard) sonra çalışır
----------------------------------------------------------------------------

create or replace function public.audits_guard_provider()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  s public.provider_services;
  err text;
  due date;
begin
  if (select kind from public.audit_areas where id = new.area_id) = 'ic' then
    if new.provider_service_id is not null or new.status in ('tamamlandi', 'onay_bekliyor') then
      raise exception 'İç denetim sahasında sağlayıcı denetimi açılamaz' using errcode = '23514';
    end if;
    return new;
  end if;
  if new.provider_service_id is null then
    raise exception 'Sağlayıcı denetimi Hizmet sağlayıcılar modülünden planlanır' using errcode = '23514';
  end if;
  select * into s from public.provider_services where id = new.provider_service_id for update;
  due := public.provider_audit_due(s.id);

  if tg_op = 'INSERT' then
    if s.area_id <> new.area_id or s.tier = 3 or s.status in ('cikarildi', 'kullanilmaz') then
      raise exception 'Bu hizmet kaydı için denetim planlanmaz' using errcode = '23514';
    end if;
    if (new.purpose = 'ilk') <> (s.status is null) then
      raise exception 'İlk değerlendirme yalnız aday kayıt için, öteki denetimler listeye alınmış kayıt için planlanır' using errcode = '23514';
    end if;
    if new.purpose = 'periyodik' and due >= today and new.planned_date > due then
      raise exception 'Periyodik denetim son tarihten (%) sonraya planlanamaz', to_char(due, 'DD.MM.YYYY') using errcode = '23514';
    end if;
  else
    if (new.provider_service_id, new.purpose, new.unscheduled_reason) is distinct from (old.provider_service_id, old.purpose, old.unscheduled_reason) then
      raise exception 'Denetimin firması ve amacı değiştirilemez' using errcode = '42501';
    end if;
    if new.planned_date <> old.planned_date and new.purpose = 'periyodik' and due >= today and new.planned_date > due then
      raise exception 'Periyodik denetim son tarihten (%) sonraya planlanamaz', to_char(due, 'DD.MM.YYYY') using errcode = '23514';
    end if;
    if new.status = 'iptal' and new.cancel_code is null then
      raise exception 'Sağlayıcı denetiminin iptal nedenini seçin (P-QM-007 5.4)' using errcode = '23514';
    end if;
    if new.status <> old.status and (old.status, new.status) not in (('planlandi', 'yurutuluyor'), ('planlandi', 'iptal'), ('yurutuluyor', 'tamamlandi'),
        ('tamamlandi', 'onay_bekliyor'), ('onay_bekliyor', 'tamamlandi'), ('onay_bekliyor', 'raporlandi')) then
      raise exception 'Sağlayıcı denetimi önce bitirilir, sonra raporu onaya gönderilir' using errcode = '23514';
    end if;
    if old.status = 'planlandi' and new.status = 'yurutuluyor' and new.planned_date <> today then
      raise exception 'Denetim planlandığı gün başlatılır; başka gün yapılacaksa önce tarihi değiştirin' using errcode = '23514';
    end if;
  end if;
  if tg_op = 'INSERT' or new.method <> old.method or (old.status = 'planlandi' and new.status = 'yurutuluyor') then
    if tg_op = 'UPDATE' and old.status <> 'planlandi' then
      raise exception 'Başlamış denetimin yöntemi değiştirilemez' using errcode = '23514';
    end if;
    err := public.provider_audit_method_error(s.id, new.purpose, new.method);
    if err is not null then raise exception '%', err using errcode = '23514'; end if;
  end if;
  return new;
end $$;
-- Ad sırası: audits_guard'dan sonra.
create trigger audits_guard_provider before insert or update on public.audits
  for each row execute function public.audits_guard_provider();

-- Ortak kuralın 3 ay sınırı sağlayıcıda, sınır geçmişse gerekçeyle aşılabilir (tasarım Bölüm 7). Kalanı 20261225000001 ile aynıdır.
do $$
declare
  src text := pg_get_functiondef('public.audits_guard()'::regprocedure);
  old_ text := 'if new.planned_date > (old.original_planned_date + interval ''3 months'')::date then';
  new_ text := 'if new.planned_date > (old.original_planned_date + interval ''3 months'')::date'
    || ' and not (new.provider_service_id is not null and public.istanbul_today() > (old.original_planned_date + interval ''3 months'')::date) then';
begin
  if position(old_ in src) = 0 then raise exception 'audits_guard beklenen metni içermiyor'; end if;
  execute replace(src, old_, new_);
end $$;

----------------------------------------------------------------------------
-- İşlemler
----------------------------------------------------------------------------

-- p: purpose, method, planned_date, lead_auditor_id, unscheduled_reason
create or replace function public.plan_provider_audit(p_service uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services := public.provider_service_for_edit(p_service, true);
  purpose_ public.audit_purpose := (p->>'purpose')::public.audit_purpose;
  day date := (p->>'planned_date')::date;
  aid uuid;
begin
  if purpose_ is null or day is null or nullif(p->>'method', '') is null or nullif(p->>'lead_auditor_id', '') is null then
    raise exception 'Denetimin türünü, yöntemini, tarihini ve baş denetçisini seçin' using errcode = '23514';
  end if;
  if purpose_ = 'plansiz' and nullif(p->>'unscheduled_reason', '') is null then
    raise exception 'Plansız denetimin nedenini seçin (P-QM-013 5.6(5))' using errcode = '23514';
  end if;
  insert into public.audits (program_id, area_id, type, title, planned_date, lead_auditor_id, provider_service_id, purpose, method, unscheduled_reason)
  select case when purpose_ in ('ilk', 'periyodik') then
           (select g.id from public.audit_programs g where g.status = 'onayli' and day between g.period_start and g.period_end order by g.period_start desc limit 1) end,
         s.area_id, case purpose_ when 'plansiz' then 'plansiz' when 'takip' then 'takip' else 'planli' end::public.audit_type,
         v.name || coalesce(', ' || s.station, ''), day, (p->>'lead_auditor_id')::uuid, s.id, purpose_, (p->>'method')::public.provider_evaluation_method,
         case when purpose_ = 'plansiz' then p->>'unscheduled_reason' end
    from public.service_providers v where v.id = s.provider_id
  returning id into aid;
  return aid;
end $$;

-- Tarih, yöntem veya baş denetçi değişikliği. Gerekçe yalnız tarih değişince zorunludur.
create or replace function public.change_provider_audit(p_audit uuid, p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audits;
  item uuid;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Denetim planını yalnız Emniyet ve Uyumluluk İzleme Direktörü değiştirir' using errcode = '42501';
  end if;
  select * into a from public.audits where id = p_audit and provider_service_id is not null for update;
  if a.id is null or a.status <> 'planlandi' then
    raise exception 'Yalnız planlanmış sağlayıcı denetimi değiştirilir' using errcode = '23514';
  end if;
  update public.audits
     set planned_date = (p->>'planned_date')::date, method = (p->>'method')::public.provider_evaluation_method, lead_auditor_id = (p->>'lead_auditor_id')::uuid,
         reschedule_reason = case when (p->>'planned_date')::date <> a.planned_date then nullif(btrim(p->>'reason'), '') else reschedule_reason end
   where id = a.id;
  -- 3 aylık yeniden planlama süresi de geçmişse sorumlu müdür bilgilendirilir.
  if (p->>'planned_date')::date <> a.planned_date and public.istanbul_today() > (a.original_planned_date + interval '3 months')::date
     and public.first_active_with_role('accountable_manager') is not null then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('action', format('3 ay içinde yapılamayan denetim yeniden planlandı, bilginize: %s %s', a.number, a.title), 'provider_services', a.provider_service_id,
            public.first_active_with_role('accountable_manager'), public.istanbul_today() + 7) returning id into item;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date)
    select item, owner_id, 'provider_decision', public.istanbul_today() from public.due_items where id = item;
  end if;
end $$;

create or replace function public.cancel_provider_audit(p_audit uuid, p_code text, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Denetimi yalnız Emniyet ve Uyumluluk İzleme Direktörü iptal eder' using errcode = '42501';
  end if;
  if coalesce(p_code not in ('sozlesme_iptali', 'surec_kaldirildi', 'mucbir_sebep'), true) or nullif(btrim(p_note), '') is null then
    raise exception 'İptal nedenini seçin ve açıklayın (P-QM-007 5.4)' using errcode = '23514';
  end if;
  update public.audits set status = 'iptal', cancel_code = p_code, cancel_reason = btrim(p_note)
   where id = p_audit and status = 'planlandi' and provider_service_id is not null;
  if not found then
    raise exception 'Yalnız planlanmış sağlayıcı denetimi iptal edilir' using errcode = '23514';
  end if;
end $$;

-- P-QM-007 5.3(3): son denetimde Seviye 1 yok, açık bulgu yok, risk düşük, gerekçe yazılı, SM bilgili.
create or replace function public.extend_provider_interval(p_service uuid, p_low_risk boolean, p_reason text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services := public.provider_service_for_edit(p_service, true);
  a public.audits;
  item uuid;
begin
  select * into a from public.audits x where x.provider_service_id = s.id and x.status = 'raporlandi' and x.purpose in ('ilk', 'periyodik')
   order by x.performed_on desc, x.reported_at desc limit 1;
  if s.approval_state <> 'otorite_onayli' or s.status is distinct from 'onayli' or a.id is null then
    raise exception 'Aralık yalnız otorite onaylı, Onaylı statüdeki ve denetimi raporlanmış sağlayıcıda uzatılır (P-QM-013 5.6)' using errcode = '23514';
  end if;
  if exists (select 1 from public.findings f where f.audit_id = a.id and f.level = 'seviye_1')
     or exists (select 1 from public.findings f where f.provider_service_id = s.id and f.status <> 'kapandi') then
    raise exception 'Son denetimde Seviye 1 veya açık bulgu varken aralık uzatılmaz (P-QM-007 5.3(3))' using errcode = '23514';
  end if;
  if p_low_risk is not true or nullif(btrim(p_reason), '') is null then
    raise exception 'Riskin düşük olduğunu teyit edin ve gerekçeyi yazın (P-QM-007 5.3(3))' using errcode = '23514';
  end if;
  if public.first_active_with_role('accountable_manager') is null then
    raise exception 'Sorumlu Müdür hesabı olmadan aralık uzatılamaz; bilgilendirme zorunludur' using errcode = '23514';
  end if;
  update public.provider_services set interval_audit_id = a.id, interval_reason = btrim(p_reason), interval_extended_by = auth.uid() where id = s.id;
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  values ('action', format('Denetim aralığı 24 aya uzatıldı, bilginize: %s. %s', a.title, btrim(p_reason)), 'provider_services', s.id,
          public.first_active_with_role('accountable_manager'), public.istanbul_today() + 7) returning id into item;
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select item, owner_id, 'provider_decision', public.istanbul_today() from public.due_items where id = item;
end $$;

-- SHGM rapora dayanılmasına itiraz ederse denetim işi açılır (5.7(2)).
create or replace function public.provider_report_objected()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'provider_decision', 'SHGM itirazı: denetim planlayın: ' || p.name || ' (' || s.scope || ')', 'provider_services', s.id, auth.uid(), public.istanbul_today() + 7
    from public.provider_services s join public.service_providers p on p.id = s.provider_id where s.id = new.service_id;
  return null;
end $$;
create trigger provider_report_objected after update of authority_objected_on on public.provider_reports
  for each row when (old.authority_objected_on is null and new.authority_objected_on is not null) execute function public.provider_report_objected();

do $$
declare
  fn text;
begin
  foreach fn in array array['audit_provider(uuid)', 'provider_audit_method_error(uuid, public.audit_purpose, public.provider_evaluation_method)',
      'plan_provider_audit(uuid, jsonb)', 'change_provider_audit(uuid, jsonb)', 'cancel_provider_audit(uuid, text, text)', 'extend_provider_interval(uuid, boolean, text)',
      'provider_audit_due(uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
  foreach fn in array array['audits_guard_provider()', 'provider_report_objected()'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated, service_role', fn);
  end loop;
end $$;
