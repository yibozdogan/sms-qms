-- Paket 3 kod incelemesinin düzeltmeleri.

create or replace function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare
  src text := pg_get_functiondef(p_fn);
begin
  if (length(src) - length(replace(src, p_old, ''))) / length(p_old) <> 1 then
    raise exception '% beklenen metni tam bir kez içermiyor: %', p_fn, p_old;
  end if;
  execute replace(src, p_old, p_new);
end $$;

do $do$
begin
  -- Açık Seviye 1 varken "Koşullu devam" da verilemez; Direktör'ün askı işi açık kalır (tasarım Bölüm 5, P-QM-013 5.9(5)).
  perform pg_temp.patch('public.decide_provider_status(uuid, jsonb, jsonb)',
    $$if (target = 'onayli' or (target = 'kosullu' and s.status is distinct from 'onayli'))
     and exists (select 1 from public.findings f$$,
    $$if target in ('onayli', 'kosullu')
     and exists (select 1 from public.findings f$$);
  -- Koşullu'dan Onaylı'ya: açık Seviye 2 yok ve askıdan sonra yapılmış yeni bir denetim var (K5).
  perform pg_temp.patch('public.decide_provider_status(uuid, jsonb, jsonb)', $$-- Hizmete açan kararlarda onayın$$,
    $$if target = 'onayli' and s.status = 'kosullu' then
    if exists (select 1 from public.findings f where f.provider_service_id = s.id and f.level = 'seviye_2' and f.status <> 'kapandi') then
      raise exception 'Açık Seviye 2 bulgu varken Onaylı olmaz; önce bulguyu kapatın (P-QM-013 5.10)' using errcode = '23514';
    end if;
    if e.evaluated_on < (select max((x.created_at at time zone 'Europe/Istanbul')::date) from public.provider_status_events x
                          where x.service_id = s.id and x.old_status = 'askida' and x.new_status = 'kosullu') then
      raise exception 'Askıdan sonra Onaylı olması için askıdan çıkıştan sonra yapılmış bir denetim gerekir' using errcode = '23514';
    end if;
  end if;
  -- Hizmete açan kararlarda onayın$$);
  -- Satırlar kilitlenir: yolda olan bir yanıt, eksik denetiminden sonra satırı değiştiremez.
  perform pg_temp.patch('public.finish_provider_audit(uuid, date)', $$select string_agg(x.sort_order::text$$,
    $$perform 1 from public.audit_checklist_items x where x.audit_id = a.id order by x.id for update;
  select string_agg(x.sort_order::text$$);
  -- Düzeltme, onaylanmış içeriğin üzerine yazılır; firmanın bugünkü bilgisi eski rapora girmez.
  perform pg_temp.patch('public.revise_provider_report(uuid, jsonb, text)',
    $$select a.id, max(r.revision) + 1, public.provider_report_content(a.id), btrim(p_reason), auth.uid() from public.audit_report_revisions r where r.audit_id = a.id;$$,
    $$select a.id, r.revision + 1, r.content || jsonb_build_object('summary', btrim(p->>'summary'), 'data', p - 'summary'), btrim(p_reason), auth.uid()
    from public.audit_report_revisions r where r.audit_id = a.id order by r.revision desc limit 1;$$);
end $do$;

-- NCR bağlantısını yalnız işlevler kurar. Tetikleyici çağıranın yetkisiyle çalışır; SECURITY DEFINER içinde current_user işlev sahibidir.
create or replace function public.audit_items_finding_link_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon') and exists (select 1 from public.audits a where a.id = new.audit_id and a.provider_service_id is not null) then
    raise exception 'Sağlayıcı denetiminde bulgu bağlantısını sistem kurar' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger audit_items_finding_link_guard before update on public.audit_checklist_items
  for each row when (new.finding_id is distinct from old.finding_id) execute function public.audit_items_finding_link_guard();

create or replace function public.findings_provider_owner_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon') then
    raise exception 'Sağlayıcı bulgusunun sahibi sahanın direktörüdür' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger findings_provider_owner_guard before update on public.findings
  for each row when (old.provider_service_id is not null and (new.area_id, new.owner_id) is distinct from (old.area_id, old.owner_id))
  execute function public.findings_provider_owner_guard();

-- Sahanın direktörü değişince açık bulgular ve işleri yenisine geçer.
create or replace function public.audit_areas_move_findings()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.findings set owner_id = new.manager_id where area_id = new.id and provider_service_id is not null and status <> 'kapandi' and owner_id <> new.manager_id;
  return null;
end $$;
create trigger audit_areas_move_findings after update of manager_id on public.audit_areas
  for each row when (new.kind = 'saglayici' and new.manager_id is distinct from old.manager_id) execute function public.audit_areas_move_findings();

-- Raporu onaylanmamış denetim de açık sayılır (SHT-UYUMLULUK İZLEME 9(7)).
create or replace function public.audit_areas_manager_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.manager_id is distinct from old.manager_id and exists (
    select 1 from public.audits a
     where a.area_id = new.id and a.lead_auditor_id = new.manager_id
       and a.status not in ('raporlandi', 'iptal')
  ) then
    raise exception 'Bu kişi sahada açık bir denetimin baş denetçisi; idari sorumlu yapılamaz (SHT-UYUMLULUK İZLEME 9(7))'
      using errcode = '23514';
  end if;
  return new;
end $$;

-- Rapora dayanan kararlar da raporla gelir: baş denetçi karar geçmişini göremese de F-QM-013 Bölüm 8 doğru basılır.
create or replace function public.provider_report(p_audit uuid, p_revision integer)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  v record;
  decisions jsonb;
begin
  if not (public.is_aal2() and public.is_active_user() and public.can_see_audit(p_audit)) then return null; end if;
  select jsonb_build_object('decisions', coalesce(jsonb_agg(jsonb_build_object('new_status', e.new_status, 'note', e.note, 'created_at', e.created_at) order by e.seq), '[]'))
    into decisions from public.provider_status_events e where e.audit_id = p_audit;
  select r.revision, r.reason, r.content, r.approved_at, p.full_name into v from public.audit_report_revisions r join public.profiles p on p.id = r.approved_by
   where r.audit_id = p_audit and (p_revision is null or r.revision = p_revision) order by r.revision desc limit 1;
  if found then
    return v.content || decisions || jsonb_build_object('revision', v.revision, 'revision_reason', v.reason, 'approved_at', v.approved_at, 'approved_by', v.full_name);
  end if;
  if p_revision is not null then return null; end if;
  return public.provider_report_content(p_audit) || decisions;
end $$;

-- Uyum matrisi MMA'nın kendi denetimini gösterir; bir firmanın denetimi maddeyi "kontrol edilmiş" yapmaz. Bulgular sayılmaya devam eder.
create or replace view public.requirement_cm_status with (security_invoker = true) as
with req as (
  select q.id, r.code as regulation_code, q.ref
  from public.requirements q
  join public.regulation_revisions rv on rv.id = q.revision_id
  join public.regulations r on r.id = rv.regulation_id
),
checks as (
  select req.regulation_code, req.ref,
    count(*) as checked_count,
    max((a.reported_at at time zone 'Europe/Istanbul')::date) as last_checked_on,
    count(*) filter (where i.result in ('uygunsuz', 'gozlem')) as nonconform_count
  from public.audit_checklist_item_refs x
  join public.audit_checklist_items i on i.id = x.item_id
  join public.audits a on a.id = i.audit_id and a.status = 'raporlandi' and a.provider_service_id is null
  join req on req.id = x.requirement_id
  group by req.regulation_code, req.ref
),
fnd as (
  select req.regulation_code, req.ref,
    count(*) as finding_count,
    count(*) filter (where f.status <> 'kapandi') as open_finding_count,
    count(*) filter (where f.status <> 'kapandi' and f.due_date < public.istanbul_today()) as overdue_finding_count
  from public.findings f
  join req on req.id = f.requirement_id
  group by req.regulation_code, req.ref
)
select coalesce(c.regulation_code, f.regulation_code) as regulation_code,
  coalesce(c.ref, f.ref) as ref,
  coalesce(c.checked_count, 0) as checked_count,
  c.last_checked_on,
  coalesce(c.nonconform_count, 0) as nonconform_count,
  coalesce(f.finding_count, 0) as finding_count,
  coalesce(f.open_finding_count, 0) as open_finding_count,
  coalesce(f.overdue_finding_count, 0) as overdue_finding_count
from checks c
full join fnd f on f.regulation_code = c.regulation_code and f.ref = c.ref;

revoke execute on function public.audit_items_finding_link_guard(), public.findings_provider_owner_guard(), public.audit_areas_move_findings()
  from public, anon, authenticated, service_role;
