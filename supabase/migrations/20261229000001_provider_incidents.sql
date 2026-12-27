-- Askı nedeni kayıtları: onayın askıya alınması veya iptali, kapsam dışı hizmet, erişimin reddi, ciddi emniyet olayı (P-QM-013 5.10).
-- Kayıt girilince hizmet listeden o an düşer; statü kararını yine Direktör verir.

create table public.provider_incidents (
  id uuid primary key default gen_random_uuid(),
  service_id uuid not null references public.provider_services (id),
  kind text not null check (kind in ('onay_askida', 'onay_iptal', 'kapsam_disi', 'erisim_reddi', 'emniyet_olayi')),
  occurred_on date not null,
  description text not null check (btrim(description) <> ''),
  document_id uuid references public.provider_documents (id),
  created_by uuid references public.profiles (id),
  resolved_at timestamptz,
  resolved_by uuid references public.profiles (id),
  resolution_note text,
  resolution_document_id uuid references public.provider_documents (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- Neden, açıklaması ve kanıtı olmadan kalkmış sayılmaz.
  check (resolved_at is null or (nullif(btrim(resolution_note), '') is not null and resolution_document_id is not null))
);
create index provider_incidents_service on public.provider_incidents (service_id);

alter table public.provider_incidents enable row level security;
revoke all on public.provider_incidents from anon;
revoke insert, update, delete, truncate on public.provider_incidents from authenticated;
create policy provider_incidents_aal2 on public.provider_incidents as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2());
create policy provider_incidents_active on public.provider_incidents as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user());
create policy provider_incidents_select on public.provider_incidents for select to authenticated using (public.can_see_provider_service(service_id));
select public.enable_server_timestamps('public.provider_incidents');
select public.enable_audit('public.provider_incidents');

-- Kaydı Direktör veya sahanın direktörü girer: hizmeti durduran bilgi Direktör'ü beklemez.
create or replace function public.add_provider_incident(p_service uuid, p jsonb, p_doc jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  iid uuid;
begin
  perform public.provider_service_for_edit(p_service, false);
  if nullif(p->>'occurred_on', '') is null or (p->>'occurred_on')::date > public.istanbul_today() then
    raise exception 'Olay tarihini girin; ileri bir gün olamaz' using errcode = '23514';
  end if;
  if nullif(p->>'kind', '') is null or nullif(btrim(p->>'description'), '') is null then
    raise exception 'Nedeni seçin ve açıklamasını yazın' using errcode = '23514';
  end if;
  insert into public.provider_incidents (service_id, kind, occurred_on, description, document_id, created_by)
  values (p_service, p->>'kind', (p->>'occurred_on')::date, btrim(p->>'description'),
          case when p_doc is not null then public.insert_provider_document(p_service, 'diger', p_doc) end, auth.uid())
  returning id into iid;
  return iid;
end $$;

create or replace function public.resolve_provider_incident(p_incident uuid, p_note text, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  i public.provider_incidents;
begin
  select * into i from public.provider_incidents where id = p_incident;
  perform public.provider_service_for_edit(i.service_id, true);
  if nullif(btrim(p_note), '') is null or p_doc is null then
    raise exception 'Nedenin nasıl kalktığını yazın ve belgesini ekleyin' using errcode = '23514';
  end if;
  update public.provider_incidents
     set resolved_at = now(), resolved_by = auth.uid(), resolution_note = btrim(p_note),
         resolution_document_id = public.insert_provider_document(i.service_id, 'diger', p_doc)
   where id = p_incident and resolved_at is null;
  if not found then
    raise exception 'Bu nedenin kalktığı zaten kayıtlı' using errcode = '23514';
  end if;
end $$;

-- "Yeni hizmet alınmaz" nedenlerine kalkmamış askı nedeni kayıtları eklenir; kalan satırlar aynıdır.
create or replace function public.provider_service_blocks(p_service uuid)
returns text[] language sql stable security invoker set search_path = public, pg_temp as $$
  with s as (select * from public.provider_services where id = p_service),
  current_ as (
    select a.id, a.valid_until, c.valid, c.checked_on
      from public.provider_approvals a
      left join lateral (
        select k.valid, k.checked_on from public.provider_approval_checks k join public.provider_documents d on d.id = k.document_id
         where k.approval_id = a.id and d.state <> 'hatali' order by k.seq desc limit 1) c on true
     where a.service_id = p_service and a.required
       and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id)
  )
  select coalesce(array_agg(b order by b), '{}') from (
    select 'seviye_1:' || f.id as b from public.findings f where f.provider_service_id = p_service and f.level = 'seviye_1' and f.status <> 'kapandi'
    union all
    select i.kind || ':' || i.id from public.provider_incidents i where i.service_id = p_service and i.resolved_at is null
    union all
    select 'sozlesme_onayi' from s where s.contract_needs_authority and s.contract_authority_approved_on is null
    union all
    select 'onay_yok' from s where s.approval_state = 'otorite_onayli' and not exists (select 1 from current_)
    union all
    select 'onay_gecersiz:' || id from current_ where valid = false
    union all
    select 'onay_suresi:' || id from current_
     where valid is distinct from false and valid_until < public.istanbul_today() and (checked_on is null or checked_on <= valid_until)
  ) x;
$$;

do $$
declare
  fn text;
begin
  foreach fn in array array['add_provider_incident(uuid, jsonb, jsonb)', 'resolve_provider_incident(uuid, text, jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
end $$;
