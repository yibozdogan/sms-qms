-- Tedarikçi bulgusu süresi geçince Seviye 1'e yükselmez; Seviye 2 ve süresi geçmiş kalır (tasarım K6, K10).
-- Koşullu devam veya askı kararı hizmet sağlayıcı modülüyle gelir; sorumlu müdüre giden gecikme bildirimleri o zamana kadar sürer.
create or replace view public.findings_to_escalate with (security_invoker = true) as
select f.id, f.number, f.title, f.owner_id, f.due_date
  from public.findings f
 where f.level = 'seviye_2' and f.status <> 'kapandi' and f.source <> 'otorite_denetimi'
   and f.escalated_at is null and f.due_date < public.istanbul_today()
   and not exists (select 1 from public.audits a where a.id = f.audit_id and a.type = 'tedarikci');
