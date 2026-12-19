-- Denetim kanıt dosyaları (isteğe bağlı): kontrol formu satırına fotoğraf, PDF vb. eklenir.
-- Dosya Storage'da özel 'audit-evidence' kovasında, yol: <denetim id>/<satır id>/<rastgele>-<dosya adı>.
-- Kayıtlar silinmez; dosya yalnız yürütülen denetimde, baş denetçi veya uyum yöneticisi tarafından eklenir.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('audit-evidence', 'audit-evidence', false, 20971520,
        array['image/jpeg', 'image/png', 'image/heic', 'image/webp', 'application/pdf',
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              'application/msword', 'application/vnd.ms-excel', 'text/plain'])
on conflict (id) do nothing;

create table public.audit_evidence_files (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references public.audit_checklist_items(id),
  storage_path text not null unique,
  file_name text not null check (btrim(file_name) <> ''),
  size_bytes bigint check (size_bytes >= 0),
  content_type text,
  uploaded_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index audit_evidence_files_item on public.audit_evidence_files (item_id);

-- Satıra kanıt eklenebilir mi: denetim yürütülüyor ve kişi baş denetçi veya uyum yöneticisi.
create or replace function public.can_add_evidence(p_item uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.audit_checklist_items i join public.audits a on a.id = i.audit_id
     where i.id = p_item and a.status = 'yurutuluyor'
       and (a.lead_auditor_id = auth.uid() or public.is_cm_editor())
  );
$$;
revoke execute on function public.can_add_evidence(uuid) from public, anon, service_role;
grant execute on function public.can_add_evidence(uuid) to authenticated;

-- Storage yolu bu satıra mı ait: <denetim id>/<satır id>/...
create or replace function public.evidence_path_item(p_path text)
returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  -- Biçim önce denetlenir (CASE): bozuk yolda uuid dönüşümü hata vermez, NULL döner.
  select i.id from public.audit_checklist_items i
   where i.id = case when p_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[^/]+$'
                     then split_part(p_path, '/', 2)::uuid end
     and i.audit_id = case when p_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/'
                     then split_part(p_path, '/', 1)::uuid end;
$$;
revoke execute on function public.evidence_path_item(text) from public, anon, service_role;
grant execute on function public.evidence_path_item(text) to authenticated;

-- Kayıt: yol satıra ait olmalı ve dosya Storage'a gerçekten yüklenmiş olmalı; yükleyen ve zaman sunucudan.
create or replace function public.audit_evidence_files_guard()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if public.evidence_path_item(new.storage_path) is distinct from new.item_id then
    raise exception 'Kanıt dosyasının yolu bu form satırına ait değil' using errcode = '23514';
  end if;
  if not exists (select 1 from storage.objects o where o.bucket_id = 'audit-evidence' and o.name = new.storage_path) then
    raise exception 'Kanıt dosyası yüklenmemiş' using errcode = '23514';
  end if;
  new.uploaded_by := auth.uid();
  return new;
end $$;
create trigger audit_evidence_files_guard before insert on public.audit_evidence_files
  for each row execute function public.audit_evidence_files_guard();
revoke execute on function public.audit_evidence_files_guard() from public, anon, authenticated, service_role;

alter table public.audit_evidence_files enable row level security;
revoke all on public.audit_evidence_files from anon;
revoke delete, truncate, update on public.audit_evidence_files from authenticated;
create policy audit_evidence_files_aal2 on public.audit_evidence_files as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy audit_evidence_files_active on public.audit_evidence_files as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
create policy audit_evidence_files_select on public.audit_evidence_files for select to authenticated
  using (exists (select 1 from public.audit_checklist_items i where i.id = item_id and public.can_see_audit(i.audit_id)));
create policy audit_evidence_files_insert on public.audit_evidence_files for insert to authenticated
  with check (public.can_add_evidence(item_id));
select public.enable_server_timestamps('public.audit_evidence_files');
select public.enable_audit('public.audit_evidence_files');

-- Storage: denetimi gören indirir; yürütülen denetimde baş denetçi / uyum yöneticisi yükler. Güncelleme ve silme yok.
create policy audit_evidence_read on storage.objects for select to authenticated
  using (bucket_id = 'audit-evidence' and public.is_aal2() and public.is_active_user()
         and exists (select 1 from public.audit_checklist_items i
                      where i.id = public.evidence_path_item(name) and public.can_see_audit(i.audit_id)));
create policy audit_evidence_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'audit-evidence' and public.is_aal2() and public.is_active_user()
              and public.can_add_evidence(public.evidence_path_item(name)));
