-- Saha idari sorumlusu değişebilir; ama açık bir denetimin baş denetçisi o sahanın sorumlusu yapılamaz
-- (SHT-UYUMLULUK İZLEME 9(7): denetçi kendi idari sorumluluğundaki sahayı denetleyemez).
create or replace function public.audit_areas_manager_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.manager_id is distinct from old.manager_id and exists (
    select 1 from public.audits a
     where a.area_id = new.id and a.lead_auditor_id = new.manager_id
       and a.status in ('planlandi', 'yurutuluyor')
  ) then
    raise exception 'Bu kişi sahada açık bir denetimin baş denetçisi; idari sorumlu yapılamaz (SHT-UYUMLULUK İZLEME 9(7))'
      using errcode = '23514';
  end if;
  return new;
end $$;
create trigger audit_areas_manager_guard before update of manager_id on public.audit_areas
  for each row execute function public.audit_areas_manager_guard();
revoke execute on function public.audit_areas_manager_guard() from public, anon, authenticated, service_role;
