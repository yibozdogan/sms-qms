-- Compliance Monitoring, PR 3: uyum matrisi bağlantısı ve süresinde kapanmayan bulguların sorumlu müdüre raporlanması.

-- Madde bazında denetim ve bulgu özeti. Madde, revizyondan bağımsız olarak (mevzuat kodu + madde numarası) eşlenir;
-- böylece uyum matrisindeki (belge, ref) satırı doğrudan bağlanır. Sayılar çağıranın RLS'iyle hesaplanır.
create view public.requirement_cm_status with (security_invoker = true) as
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
  from public.audit_checklist_items i
  join public.audits a on a.id = i.audit_id and a.status = 'raporlandi'
  join req on req.id = i.requirement_id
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

revoke all on public.requirement_cm_status from anon;
grant select on public.requirement_cm_status to authenticated;

-- 9(16): ek süreler dahil süresinde kapanmayan bulgular haftalık olarak sorumlu müdüre bildirilir.
-- Mevcut günlük tarama sorumluya ve onun üst yöneticisine yazar; bu, sorumlu müdürü ayrıca ve haftada bir bilgilendirir.
create or replace function public.escalate_overdue_findings()
returns integer language plpgsql security definer set search_path = public, pg_temp set timezone = 'Europe/Istanbul' as $$
declare
  inserted integer;
begin
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, am.user_id, 'escalation', current_date
    from public.findings f
    join public.due_items d on d.source_table = 'findings' and d.source_id = f.id and d.state = 'open'
    cross join lateral (
      select ur.user_id from public.user_roles ur join public.profiles p on p.id = ur.user_id
       where ur.role = 'accountable_manager' and p.active
    ) am
   where f.status <> 'kapandi' and f.due_date < current_date
  on conflict do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end $$;
revoke execute on function public.escalate_overdue_findings() from public, anon, authenticated;
grant execute on function public.escalate_overdue_findings() to service_role;

-- Pazartesi 05:30 (günlük taramadan sonra).
select cron.schedule('escalate-overdue-findings', '30 5 * * 1', $$select public.escalate_overdue_findings()$$);
