-- Hizmet sağlayıcı kaydı (P-QM-013, F-QM-010): sahalar, tatiller, sağlayıcı, hizmet, belge, onay ve statü tabloları.
-- Bütün yazma işlemleri SECURITY DEFINER fonksiyonlarla yapılır; authenticated yalnız görebildiği satırı okur.

create type public.audit_area_kind as enum ('ic', 'saglayici');
create type public.provider_service_type as enum ('bakim', 'simulator', 'egitim', 'yer_hizmeti', 'fbo', 'dispatch');
create type public.provider_approval_state as enum ('otorite_onayli', 'onaysiz');
create type public.provider_status as enum ('onayli', 'kosullu', 'askida', 'kullanilmaz', 'cikarildi');
create type public.provider_evaluation_method as enum ('yerinde', 'uzaktan', 'yazili', 'rapor');
create type public.provider_document_type as enum
  ('onay', 'teyit', 'sozlesme', 'shgm_onayi', 'ic_onay', 'degerlendirme', 'rapor', 'f_fo_024', 'risk', 'diger');
create type public.provider_document_state as enum ('guncel', 'eski', 'hatali');

alter table public.audit_areas add column kind public.audit_area_kind not null default 'ic';

-- Sağlayıcı sahaları iç denetim aralığı tablosunda görünmez.
do $$
begin
  execute format('create or replace view public.audit_area_status with (security_invoker = true) as %s',
    regexp_replace(rtrim(pg_get_viewdef('public.audit_area_status'::regclass), E'; \n'), '$', E'\n where s.kind = ''ic'''));
end $$;

-- Hizmet türünün sahası sabittir (tasarım Bölüm 3).
create or replace function public.provider_area_code(p_type public.provider_service_type)
returns text language sql immutable set search_path = public, pg_temp as $$
  select case p_type when 'bakim' then 'HS-MRO' when 'simulator' then 'HS-EGT' when 'egitim' then 'HS-EGT'
                     when 'yer_hizmeti' then 'HS-YER' when 'fbo' then 'HS-YER' else 'HS-DSP' end;
$$;

create table public.public_holidays (
  id uuid primary key default gen_random_uuid(),
  day date not null unique,
  name text not null check (btrim(name) <> ''),
  religious boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
-- Tarihi değişmeyen tam günler (2429 sayılı Kanun). Dini bayramları Direktör her yıl ekler; yarım günler iş günü sayılır.
insert into public.public_holidays (day, name)
select make_date(y, m, d), n
  from generate_series(2026, 2030) y,
       (values (1, 1, 'Yılbaşı'), (4, 23, 'Ulusal Egemenlik ve Çocuk Bayramı'), (5, 1, 'Emek ve Dayanışma Günü'),
               (5, 19, 'Atatürk''ü Anma, Gençlik ve Spor Bayramı'), (7, 15, 'Demokrasi ve Milli Birlik Günü'),
               (8, 30, 'Zafer Bayramı'), (10, 29, 'Cumhuriyet Bayramı')) h (m, d, n);

-- p_day'den sonraki p_n'inci iş günü: ilk gün, p_day'i izleyen ilk iş günüdür.
create or replace function public.business_day_after(p_day date, p_n integer)
returns date language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  d date := p_day;
  n integer := 0;
begin
  while n < p_n loop
    d := d + 1;
    if extract(isodow from d) < 6 and not exists (select 1 from public.public_holidays h where h.day = d) then
      n := n + 1;
    end if;
  end loop;
  return d;
end $$;

create table public.service_providers (
  id uuid primary key default gen_random_uuid(),
  name text not null check (btrim(name) <> ''),
  country text not null check (btrim(country) <> ''),
  city text not null check (btrim(city) <> ''),
  contact text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index service_providers_name on public.service_providers (lower(btrim(name)), lower(btrim(country)));

create table public.provider_services (
  id uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.service_providers(id),
  service_type public.provider_service_type not null,
  area_id uuid not null references public.audit_areas(id),
  station text check (station ~ '^[A-Z]{4}$'),
  scope text not null check (btrim(scope) <> ''),
  approval_state public.provider_approval_state not null,
  tier integer not null check (tier between 1 and 3),
  -- Boş statü: aday (ilk değerlendirmesi tamamlanmadı veya olumsuz).
  status public.provider_status,
  status_on date,
  last_event_id uuid,
  temporary_measure boolean not null default false,
  waived_blocks text[] not null default '{}',
  contract_no text,
  contract_date date,
  internal_approval_no text,
  contract_ends_on date,
  contract_needs_authority boolean not null,
  contract_authority_approved_on date,
  service_started_on date,
  note text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (service_type not in ('yer_hizmeti', 'fbo') or station is not null),
  check (tier = 1 or service_type in ('yer_hizmeti', 'fbo')),
  check (service_type = 'bakim' or not contract_needs_authority),
  check (contract_ends_on is null or contract_date is null or contract_ends_on >= contract_date),
  check (temporary_measure = false or status = 'kosullu')
);
-- Listeden çıkarılan kayıt geçmişte kalır; aynı hizmet için yeni ilk değerlendirme açılabilir.
create unique index provider_services_active on public.provider_services (provider_id, service_type, coalesce(station, ''))
  where status is distinct from 'cikarildi';
create index provider_services_area on public.provider_services (area_id);

create table public.provider_documents (
  id uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.service_providers(id),
  service_id uuid references public.provider_services(id),
  type public.provider_document_type not null,
  revision text,
  document_date date,
  valid_until date,
  storage_path text not null unique,
  file_name text not null check (btrim(file_name) <> ''),
  size_bytes bigint check (size_bytes >= 0),
  content_type text,
  state public.provider_document_state not null default 'guncel',
  void_reason text,
  uploaded_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (state <> 'hatali' or nullif(btrim(void_reason), '') is not null)
);
create index provider_documents_provider on public.provider_documents (provider_id, type);

-- Yenilenen onay yeni satırdır; replaces_id önceki satırı gösterir. Yenisi olmayan satır güncel onaydır.
create table public.provider_approvals (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.provider_services(id),
  name text not null check (btrim(name) <> ''),
  authority text not null check (btrim(authority) <> ''),
  number text not null check (btrim(number) <> ''),
  scope text,
  valid_until date,
  -- Zorunlu olmayan kayıtların (ör. IS-BAH) süresinin dolması hizmeti durdurmaz.
  required boolean not null default true,
  document_id uuid not null references public.provider_documents(id),
  replaces_id uuid unique references public.provider_approvals(id),
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index provider_approvals_service on public.provider_approvals (service_id);

create table public.provider_approval_checks (
  id uuid primary key default gen_random_uuid(),
  approval_id uuid not null references public.provider_approvals(id),
  method text not null check (method in ('otorite_sitesi', 'yazisma')),
  valid boolean not null,
  checked_on date not null,
  note text,
  document_id uuid not null references public.provider_documents(id),
  checked_by uuid references public.profiles(id),
  seq bigint generated always as identity,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (valid or nullif(btrim(note), '') is not null)
);
create index provider_approval_checks_approval on public.provider_approval_checks (approval_id, seq desc);

create table public.provider_status_events (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  service_id uuid not null references public.provider_services(id),
  old_status public.provider_status,
  new_status public.provider_status,
  decided_as text not null check (decided_as in ('direktor', 'sorumlu_mudur')),
  note text not null check (btrim(note) <> ''),
  article text not null,
  -- Koşullu devamın yeniden değerlendirileceği gün; kapatma süresi değildir (K6).
  follow_up_on date,
  evaluation_method public.provider_evaluation_method,
  evaluated_on date,
  report_no text,
  document_id uuid references public.provider_documents(id),
  operation_impact boolean,
  impact_note text,
  operation_decision text check (operation_decision in ('karar_surer', 'gecici_onlem', 'aski_kalkar')),
  decided_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((evaluation_method is null) = (evaluated_on is null)),
  check (operation_impact is not true or nullif(btrim(impact_note), '') is not null),
  check ((decided_as = 'sorumlu_mudur') = (operation_decision is not null))
);
create index provider_status_events_service on public.provider_status_events (service_id, seq desc);
alter table public.provider_services add constraint provider_services_last_event
  foreign key (last_event_id) references public.provider_status_events(id);

-- P-QM-013 5.7: esas alınan havuz veya uluslararası denetim raporu.
create table public.provider_reports (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.provider_services(id),
  organisation text not null check (btrim(organisation) <> ''),
  title text not null check (btrim(title) <> ''),
  report_date date not null,
  -- Bulgu ve düzeltici faaliyete erişim yoksa rapor kullanılmaz (5.7(3)).
  findings_access boolean not null check (findings_access),
  authority_notified_on date,
  authority_objected_on date,
  document_id uuid not null references public.provider_documents(id),
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.provider_feedback (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.provider_services(id),
  occurred_on date not null,
  station text,
  description text not null check (btrim(description) <> ''),
  assessment text not null check (btrim(assessment) <> ''),
  document_id uuid not null references public.provider_documents(id),
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

----------------------------------------------------------------------------
-- Görme yetkisi: yöneticiler hepsini, saha direktörü kendi sahasını görür
----------------------------------------------------------------------------

create or replace function public.can_see_provider_service(p_service uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_manager() or (public.is_aal2() and public.is_active_user() and exists (
    select 1 from public.provider_services s join public.audit_areas a on a.id = s.area_id
     where s.id = p_service and a.manager_id = auth.uid()));
$$;
create or replace function public.can_see_provider(p_provider uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_manager() or (public.is_aal2() and public.is_active_user() and exists (
    select 1 from public.provider_services s join public.audit_areas a on a.id = s.area_id
     where s.provider_id = p_provider and a.manager_id = auth.uid()));
$$;
-- Modül menüsü: yönetici veya bir sağlayıcı sahasının direktörü.
create or replace function public.can_open_providers()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.is_manager() or (public.is_aal2() and public.is_active_user() and exists (
    select 1 from public.audit_areas a where a.kind = 'saglayici' and a.manager_id = auth.uid()));
$$;

do $$
declare
  t text;
begin
  foreach t in array array['public_holidays', 'service_providers', 'provider_services', 'provider_documents', 'provider_approvals',
                           'provider_approval_checks', 'provider_status_events', 'provider_reports', 'provider_feedback'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete, truncate on public.%I from authenticated', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2())', t || '_aal2', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user())', t || '_active', t);
    perform public.enable_server_timestamps(format('public.%I', t)::regclass);
    perform public.enable_audit(format('public.%I', t)::regclass);
  end loop;
end $$;

create policy service_providers_select on public.service_providers for select to authenticated using (public.can_see_provider(id));
create policy provider_services_select on public.provider_services for select to authenticated using (public.can_see_provider_service(id));
-- Hizmete bağlı belge o hizmeti, firmaya bağlı belge firmayı görebilene açılır.
create policy provider_documents_select on public.provider_documents for select to authenticated
  using (case when service_id is null then public.can_see_provider(provider_id) else public.can_see_provider_service(service_id) end);
create policy provider_approvals_select on public.provider_approvals for select to authenticated using (public.can_see_provider_service(service_id));
create policy provider_approval_checks_select on public.provider_approval_checks for select to authenticated
  using (exists (select 1 from public.provider_approvals p where p.id = approval_id and public.can_see_provider_service(p.service_id)));
create policy provider_status_events_select on public.provider_status_events for select to authenticated using (public.can_see_provider_service(service_id));
create policy provider_reports_select on public.provider_reports for select to authenticated using (public.can_see_provider_service(service_id));
create policy provider_feedback_select on public.provider_feedback for select to authenticated using (public.can_see_provider_service(service_id));

-- Tatil takvimini Direktör yazar.
grant insert (day, name, religious), delete on public.public_holidays to authenticated;
create policy public_holidays_select on public.public_holidays for select to authenticated using (true);
create policy public_holidays_insert on public.public_holidays for insert to authenticated with check (public.has_role('compliance_manager'));
create policy public_holidays_delete on public.public_holidays for delete to authenticated using (public.has_role('compliance_manager'));

----------------------------------------------------------------------------
-- Belge deposu: 'provider-documents', yol <sağlayıcı id>/<rastgele>-<dosya adı>
----------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
select 'provider-documents', 'provider-documents', false, 20971520,
       array['image/jpeg', 'image/png', 'image/heic', 'image/webp', 'application/pdf',
             'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
             'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
             'application/msword', 'application/vnd.ms-excel', 'text/plain']
on conflict (id) do nothing;

create or replace function public.provider_path_owner(p_path text)
returns uuid language sql immutable set search_path = public, pg_temp as $$
  select case when p_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[^/]+$' then split_part(p_path, '/', 1)::uuid end;
$$;
create or replace function public.can_upload_provider_document(p_provider uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.service_providers p where p.id = p_provider)
     and (public.has_role('compliance_manager') or public.has_role('accountable_manager')
          or (public.is_aal2() and public.is_active_user() and exists (
                select 1 from public.provider_services s join public.audit_areas a on a.id = s.area_id
                 where s.provider_id = p_provider and a.manager_id = auth.uid())));
$$;
create policy provider_documents_read on storage.objects for select to authenticated
  using (bucket_id = 'provider-documents' and exists (select 1 from public.provider_documents d where d.storage_path = name));
create policy provider_documents_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'provider-documents' and public.can_upload_provider_document(public.provider_path_owner(name)));

do $$
declare
  fn text;
begin
  foreach fn in array array['can_see_provider_service(uuid)', 'can_see_provider(uuid)', 'can_open_providers()',
                            'provider_path_owner(text)', 'can_upload_provider_document(uuid)', 'business_day_after(date, integer)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
end $$;
revoke execute on function public.provider_area_code(public.provider_service_type) from public, anon, authenticated, service_role;
