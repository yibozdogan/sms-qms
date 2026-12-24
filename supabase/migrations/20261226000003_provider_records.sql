-- Sağlayıcı kayıt işlemleri. Belge ve bağlı kayıt tek işlemde yazılır; biri başarısızsa hiçbiri kalmaz.

create or replace function public.setup_provider_areas(p_managers jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r record;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Sağlayıcı sahalarını yalnız Emniyet ve Uyumluluk İzleme Direktörü tanımlar' using errcode = '42501';
  end if;
  for r in select * from (values ('HS-MRO', 'Bakım kuruluşları'), ('HS-EGT', 'Simülatör ve eğitim sağlayıcıları'),
                                 ('HS-YER', 'Yer hizmetleri ve FBO'), ('HS-DSP', 'Dispatch sağlayıcıları')) v (code, name) loop
    if not exists (select 1 from public.profiles p where p.id = (p_managers->>r.code)::uuid and p.active) then
      raise exception '% sahası için etkin bir sorumlu seçin', r.code using errcode = '23514';
    end if;
    insert into public.audit_areas (code, name, manager_id, kind) values (r.code, r.name, (p_managers->>r.code)::uuid, 'saglayici')
    on conflict (code) do update set manager_id = excluded.manager_id where audit_areas.kind = 'saglayici';
    if not found then
      raise exception '% kodu bir iç denetim sahasında kullanılıyor', r.code using errcode = '23514';
    end if;
  end loop;
end $$;

-- Firma ve hizmet kaydı. Direktör her sahaya, saha direktörü kendi sahasına aday ekler (P-QM-013 5.3(1)).
create or replace function public.add_provider_service(p jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.audit_areas;
  prov uuid := (p->>'provider_id')::uuid;
  typ public.provider_service_type := (p->>'service_type')::public.provider_service_type;
  sid uuid;
begin
  select * into a from public.audit_areas where code = public.provider_area_code(typ) and kind = 'saglayici' and active;
  if a.id is null then
    raise exception 'Önce sağlayıcı sahalarının sorumluları tanımlanmalı' using errcode = '23514';
  end if;
  if not (public.has_role('compliance_manager') or (public.can_open_providers() and a.manager_id = auth.uid())) then
    raise exception 'Bu hizmet türü için kayıt açma yetkiniz yok' using errcode = '42501';
  end if;
  if prov is null then
    if exists (select 1 from public.service_providers s where lower(btrim(s.name)) = lower(btrim(p->>'name')) and lower(btrim(s.country)) = lower(btrim(p->>'country'))) then
      raise exception 'Bu firma zaten kayıtlı; hizmeti mevcut kayda ekleyin' using errcode = '23514';
    end if;
    insert into public.service_providers (name, country, city, contact, created_by)
    values (btrim(p->>'name'), btrim(p->>'country'), btrim(p->>'city'), nullif(btrim(p->>'contact'), ''), auth.uid()) returning id into prov;
  elsif not public.can_see_provider(prov) then
    raise exception 'Firma bulunamadı' using errcode = '42501';
  end if;
  if typ in ('yer_hizmeti', 'fbo') and coalesce(p->>'station', '') !~ '^[A-Z]{4}$' then
    raise exception 'Yer hizmetleri ve FBO için dört harfli istasyon kodu zorunludur' using errcode = '23514';
  end if;
  if exists (select 1 from public.provider_services s where s.provider_id = prov and s.service_type = typ
              and coalesce(s.station, '') = coalesce(nullif(p->>'station', ''), '') and s.status is distinct from 'cikarildi') then
    raise exception 'Bu firmanın aynı hizmeti zaten kayıtlı' using errcode = '23514';
  end if;
  insert into public.provider_services (provider_id, service_type, area_id, station, scope, approval_state, tier, contract_needs_authority, note, created_by)
  values (prov, typ, a.id, nullif(p->>'station', ''), btrim(p->>'scope'), (p->>'approval_state')::public.provider_approval_state,
          case when typ in ('yer_hizmeti', 'fbo') then (p->>'tier')::integer else 1 end,
          typ = 'bakim' and coalesce((p->>'contract_needs_authority')::boolean, true), nullif(btrim(p->>'note'), ''), auth.uid())
  returning id into sid;
  return sid;
end $$;

-- Ortak iç yardımcı: hizmeti kilitler, saha direktörü veya Direktör olduğunu denetler.
create or replace function public.provider_service_for_edit(p_service uuid, p_director_only boolean)
returns public.provider_services language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services;
begin
  if auth.uid() is null or not (public.has_role('compliance_manager') or (not p_director_only and public.can_open_providers()
      and exists (select 1 from public.provider_services x join public.audit_areas a on a.id = x.area_id where x.id = p_service and a.manager_id = auth.uid()))) then
    raise exception 'Bu işlem için yetkiniz yok' using errcode = '42501';
  end if;
  select * into s from public.provider_services where id = p_service for update;
  if s.id is null then
    raise exception 'Hizmet kaydı bulunamadı' using errcode = '23514';
  end if;
  if s.status = 'cikarildi' then
    raise exception 'Listeden çıkarılan kayıt değiştirilemez; yeni ilk değerlendirme açın' using errcode = '23514';
  end if;
  return s;
end $$;

-- Dosyası yüklenmiş belgeyi kaydeder. Yeni sözleşme önceki sözleşmeyi "eski" yapar.
create or replace function public.insert_provider_document(p_service uuid, p_type public.provider_document_type, p_doc jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  prov uuid;
  did uuid;
  obj record;
begin
  select provider_id into prov from public.provider_services where id = p_service;
  if p_doc is null or public.provider_path_owner(p_doc->>'path') is distinct from prov then
    raise exception 'Belge dosyası seçilmemiş veya bu firmaya ait değil' using errcode = '23514';
  end if;
  select o.metadata into obj from storage.objects o where o.bucket_id = 'provider-documents' and o.name = p_doc->>'path';
  if not found then
    raise exception 'Belge dosyası yüklenmemiş' using errcode = '23514';
  end if;
  if p_type in ('sozlesme', 'shgm_onayi') then
    update public.provider_documents set state = 'eski' where service_id = p_service and type = p_type and state = 'guncel';
  end if;
  insert into public.provider_documents (provider_id, service_id, type, revision, document_date, valid_until, storage_path, file_name, size_bytes, content_type, uploaded_by)
  values (prov, p_service, p_type, nullif(btrim(p_doc->>'revision'), ''), nullif(p_doc->>'document_date', '')::date, nullif(p_doc->>'valid_until', '')::date,
          p_doc->>'path', left(p_doc->>'name', 200), (obj.metadata->>'size')::bigint, obj.metadata->>'mimetype', auth.uid())
  returning id into did;
  return did;
end $$;

create or replace function public.add_provider_document(p_service uuid, p_type public.provider_document_type, p_doc jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.provider_service_for_edit(p_service, false);
  -- Bu türler kendi kaydıyla birlikte eklenir; tek başına eklenirse kural işlemez.
  if p_type in ('onay', 'teyit', 'rapor', 'f_fo_024', 'risk', 'sozlesme', 'shgm_onayi') then
    raise exception 'Bu belge türü kendi formundan eklenir' using errcode = '23514';
  end if;
  return public.insert_provider_document(p_service, p_type, p_doc);
end $$;

create or replace function public.void_provider_document(p_document uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  d public.provider_documents;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Belgeyi yalnız Emniyet ve Uyumluluk İzleme Direktörü hatalı işaretler' using errcode = '42501';
  end if;
  if nullif(btrim(p_reason), '') is null then
    raise exception 'Gerekçe zorunludur' using errcode = '23514';
  end if;
  select * into d from public.provider_documents where id = p_document for update;
  if d.id is null or d.state = 'hatali' then
    raise exception 'Belge bulunamadı veya zaten hatalı işaretli' using errcode = '23514';
  end if;
  if exists (select 1 from public.provider_status_events e where e.document_id = d.id)
     or exists (select 1 from public.provider_reports r where r.document_id = d.id)
     or exists (select 1 from public.provider_feedback f where f.document_id = d.id) then
    raise exception 'Bu belge bir kararın veya kaydın dayanağı; hatalı işaretlenemez' using errcode = '23514';
  end if;
  if exists (select 1 from public.provider_approvals a where a.document_id = d.id
              and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id)) then
    raise exception 'Bu belge güncel onayın belgesi; önce doğru belgeyle onayı yenileyin' using errcode = '23514';
  end if;
  update public.provider_documents set state = 'hatali', void_reason = btrim(p_reason) where id = d.id;
end $$;

-- Onay veya yenilemesi. Saha direktörü yalnız aday kayda ekler; sonrasını Direktör yönetir.
create or replace function public.add_provider_approval(p_service uuid, p jsonb, p_doc jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services := public.provider_service_for_edit(p_service, false);
  old public.provider_approvals;
  until_ date := nullif(p->>'valid_until', '')::date;
  aid uuid;
begin
  if s.status is not null and not public.has_role('compliance_manager') then
    raise exception 'Değerlendirilmiş kaydın onayını yalnız Emniyet ve Uyumluluk İzleme Direktörü değiştirir' using errcode = '42501';
  end if;
  if until_ is null and coalesce((p->>'indefinite')::boolean, false) = false then
    raise exception 'Geçerlilik tarihini girin veya "süresiz" seçin' using errcode = '23514';
  end if;
  if until_ < public.istanbul_today() then
    raise exception 'Süresi dolmuş onay belgesi kaydedilemez' using errcode = '23514';
  end if;
  if nullif(p->>'replaces_id', '') is not null then
    select * into old from public.provider_approvals where id = (p->>'replaces_id')::uuid and service_id = p_service;
    if old.id is null or exists (select 1 from public.provider_approvals n where n.replaces_id = old.id) then
      raise exception 'Yenilenecek onay güncel değil; sayfayı yenileyin' using errcode = '23514';
    end if;
    -- Farklı otoritenin onayı birbirinin yerine geçmez.
    if lower(btrim(old.authority)) <> lower(btrim(p->>'authority')) then
      raise exception 'Farklı otoritenin onayı bu onayın yerine geçmez; yeni onay olarak ekleyin' using errcode = '23514';
    end if;
    update public.provider_documents set state = 'eski' where id = old.document_id and state = 'guncel';
  end if;
  insert into public.provider_approvals (service_id, name, authority, number, scope, valid_until, required, document_id, replaces_id, created_by)
  values (p_service, btrim(p->>'name'), btrim(p->>'authority'), btrim(p->>'number'), nullif(btrim(p->>'scope'), ''), until_,
          coalesce(old.required, (p->>'required')::boolean, true), public.insert_provider_document(p_service, 'onay', p_doc), old.id, auth.uid())
  returning id into aid;
  return aid;
end $$;

-- K3: belge gelmeden geçerliliğin otorite sitesinden veya yazışmayla teyidi.
create or replace function public.check_provider_approval(p_approval uuid, p_method text, p_valid boolean, p_note text, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  a public.provider_approvals;
begin
  select * into a from public.provider_approvals where id = p_approval;
  perform public.provider_service_for_edit(a.service_id, true);
  if exists (select 1 from public.provider_approvals n where n.replaces_id = a.id) then
    raise exception 'Bu onayın yenisi kayıtlı; teyidi güncel onaya girin' using errcode = '23514';
  end if;
  if not p_valid and nullif(btrim(p_note), '') is null then
    raise exception 'Onayın neden geçersiz olduğunu yazın' using errcode = '23514';
  end if;
  insert into public.provider_approval_checks (approval_id, method, valid, checked_on, note, document_id, checked_by)
  values (a.id, p_method, p_valid, public.istanbul_today(), nullif(btrim(p_note), ''), public.insert_provider_document(a.service_id, 'teyit', p_doc), auth.uid());
end $$;

create or replace function public.save_provider_contract(p_service uuid, p jsonb, p_doc jsonb, p_authority_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  s public.provider_services := public.provider_service_for_edit(p_service, false);
  approved date := nullif(p->>'authority_approved_on', '')::date;
  needs boolean := s.service_type = 'bakim' and coalesce((p->>'needs_authority')::boolean, s.contract_needs_authority);
begin
  if needs is distinct from s.contract_needs_authority and not public.has_role('compliance_manager') then
    raise exception 'SHGM onayı gerekip gerekmediğini yalnız Emniyet ve Uyumluluk İzleme Direktörü değiştirir' using errcode = '42501';
  end if;
  if approved > public.istanbul_today() then
    raise exception 'SHGM onay tarihi ileri bir gün olamaz' using errcode = '23514';
  end if;
  if nullif(p->>'ends_on', '')::date < nullif(p->>'date', '')::date then
    raise exception 'Sözleşme bitişi sözleşme tarihinden önce olamaz' using errcode = '23514';
  end if;
  if approved is not null and approved is distinct from s.contract_authority_approved_on and p_authority_doc is null then
    raise exception 'SHGM onayının belgesini ekleyin' using errcode = '23514';
  end if;
  -- Numarası değişen bakım sözleşmesi yeniden SHGM onayı ister (P-QM-013 5.5(4)).
  if needs and approved is not null and s.contract_no is not null and s.contract_no is distinct from nullif(btrim(p->>'no'), '')
     and p_authority_doc is null then
    raise exception 'Yeni sözleşme için SHGM onayını belgesiyle yeniden girin veya onay tarihini boş bırakın' using errcode = '23514';
  end if;
  if p_doc is not null then perform public.insert_provider_document(p_service, 'sozlesme', p_doc); end if;
  if p_authority_doc is not null then perform public.insert_provider_document(p_service, 'shgm_onayi', p_authority_doc); end if;
  update public.provider_services
     set contract_no = nullif(btrim(p->>'no'), ''), contract_date = nullif(p->>'date', '')::date, internal_approval_no = nullif(btrim(p->>'internal_no'), ''),
         contract_ends_on = nullif(p->>'ends_on', '')::date, service_started_on = nullif(p->>'started_on', '')::date,
         contract_needs_authority = needs, contract_authority_approved_on = case when needs then approved end
   where id = p_service;
end $$;

create or replace function public.add_provider_report(p_service uuid, p jsonb, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.provider_service_for_edit(p_service, true);
  if coalesce((p->>'findings_access')::boolean, false) = false then
    raise exception 'Bulgulara ve düzeltici faaliyetlere erişim yoksa rapor esas alınamaz (P-QM-013 5.7(3))' using errcode = '23514';
  end if;
  insert into public.provider_reports (service_id, organisation, title, report_date, findings_access, authority_notified_on, document_id, created_by)
  values (p_service, btrim(p->>'organisation'), btrim(p->>'title'), (p->>'report_date')::date, true, nullif(p->>'authority_notified_on', '')::date,
          public.insert_provider_document(p_service, 'rapor', p_doc), auth.uid());
end $$;

-- SHGM itiraz ederse rapor esas alınmaz (5.7(2)).
create or replace function public.object_provider_report(p_report uuid, p_on date)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Bu işlem için yetkiniz yok' using errcode = '42501';
  end if;
  update public.provider_reports set authority_objected_on = p_on
   where id = p_report and authority_objected_on is null and p_on between report_date and public.istanbul_today();
  if not found then
    raise exception 'İtiraz tarihi geçersiz veya itiraz zaten kayıtlı' using errcode = '23514';
  end if;
end $$;

create or replace function public.add_provider_feedback(p_service uuid, p jsonb, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.provider_service_for_edit(p_service, true);
  if (p->>'occurred_on')::date > public.istanbul_today() then
    raise exception 'Bildirim tarihi ileri bir gün olamaz' using errcode = '23514';
  end if;
  insert into public.provider_feedback (service_id, occurred_on, station, description, assessment, document_id, created_by)
  values (p_service, (p->>'occurred_on')::date, nullif(p->>'station', ''), btrim(p->>'description'), btrim(p->>'assessment'),
          public.insert_provider_document(p_service, 'f_fo_024', p_doc), auth.uid());
end $$;

do $$
declare
  fn text;
begin
  foreach fn in array array['setup_provider_areas(jsonb)', 'add_provider_service(jsonb)', 'add_provider_document(uuid, public.provider_document_type, jsonb)',
      'void_provider_document(uuid, text)', 'add_provider_approval(uuid, jsonb, jsonb)', 'check_provider_approval(uuid, text, boolean, text, jsonb)',
      'save_provider_contract(uuid, jsonb, jsonb, jsonb)', 'add_provider_report(uuid, jsonb, jsonb)', 'object_provider_report(uuid, date)',
      'add_provider_feedback(uuid, jsonb, jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
  foreach fn in array array['provider_service_for_edit(uuid, boolean)', 'insert_provider_document(uuid, public.provider_document_type, jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated, service_role', fn);
  end loop;
end $$;
