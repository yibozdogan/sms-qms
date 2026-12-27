import type { SupabaseClient } from "@supabase/supabase-js";

export type Task = { source_table: string; source_id: string | null; kind: string };
/** source_id sayfanın istediği kimlik olmadığında resolveTargets'ın bulduğu kimlik. */
export type Target = { findingId: string } | { auditId: string } | { providerId: string; serviceId: string };

/** Görevin kaydına giden sayfa. Eşlenemeyen tür veya çözülemeyen kimlik null döner. */
export function taskHref({ source_table, source_id }: Task, target?: Target): string | null {
  if (!source_id) return null;
  switch (source_table) {
    case "findings":
    case "provider_findings":
      return `/bulgular/${source_id}`;
    case "audits":
    case "provider_audits":
      return `/denetim/${source_id}`;
    case "audit_programs":
      return "/denetim";
    case "regulation_revisions":
      return `/mevzuat/${source_id}`;
    case "provider_audit_due":
      return `/saglayicilar/takvim?planla=${source_id}#planla`;
    case "provider_quarter":
      // Kimliğin son bölümü dönemi taşır (open_provider_quarter_report).
      return `/saglayicilar/rapor${source_id.replace(/^.*-(20\d{2})0{7}([1-4])$|^.*$/, (_, y, q) => (y ? `?donem=${y}-${q}` : ""))}`;
  }
  if (!target) return null;
  if ("findingId" in target) return `/bulgular/${target.findingId}`;
  if ("auditId" in target) return `/denetim/${target.auditId}`;
  return `/saglayicilar/firmalar/${target.providerId}?hizmet=${target.serviceId}`;
}

// due_items_finding_guard'ın son hâli (20261229000002): bu kaynakların işi elle kapatılamaz.
export const GUARDED = new Set(["findings", "audits", "finding_effectiveness_checks", "provider_approvals", "provider_status_events",
  "provider_findings", "provider_audits", "provider_overdue", "provider_suggestions", "provider_audit_due"]);

/** Mevzuat gözden geçirmesi kendi sayfasında kapanır. Kalan işleri (ör. SHGM bildirimi, Kademe 2 değerlendirmesi) sistem kapatmaz, sahibi kapatır. */
export function closableByHand({ source_table, kind }: Task): boolean {
  return kind !== "regulation_review" && !GUARDED.has(source_table);
}

/** Dolaylı kaynakların kimliklerini tablo başına tek sorguyla çözer. Kullanıcının oturumuyla çağrılır: RLS'in göstermediği kayıt haritada yer almaz. */
export async function resolveTargets(db: SupabaseClient, tasks: Task[]): Promise<Map<string, Target>> {
  const idsOf = (table: string) => tasks.filter((t) => t.source_table === table && t.source_id).map((t) => t.source_id!);
  async function rows(table: string, columns: string, ids: string[]) {
    if (ids.length === 0) return [];
    const { data, error } = await db.from(table).select(columns).in("id", [...new Set(ids)]);
    if (error) console.error(`${table} görev bağlantısı sorgusu başarısız:`, error.message);
    return (data ?? []) as unknown as Record<string, string>[];
  }

  const overdue = idsOf("provider_overdue");
  const [checks, approvals, events, findings, audits] = await Promise.all([
    rows("finding_effectiveness_checks", "id, finding_id", idsOf("finding_effectiveness_checks")),
    rows("provider_approvals", "id, service_id", idsOf("provider_approvals")),
    rows("provider_status_events", "id, service_id", idsOf("provider_status_events")),
    // Gecikme işinin kaynağı bulgu ya da denetimdir.
    rows("findings", "id", overdue),
    rows("audits", "id", overdue),
  ]);
  const direct = [...idsOf("provider_services"), ...idsOf("provider_suggestions")];
  const services = await rows("provider_services", "id, provider_id", [...direct, ...[...approvals, ...events].map((r) => r.service_id)]);
  const providerOf = new Map(services.map((s) => [s.id, s.provider_id]));

  const targets = new Map<string, Target>();
  for (const c of checks) targets.set(c.id, { findingId: c.finding_id });
  for (const f of findings) targets.set(f.id, { findingId: f.id });
  for (const a of audits) targets.set(a.id, { auditId: a.id });
  for (const [sourceId, serviceId] of [...direct.map((id) => [id, id]), ...[...approvals, ...events].map((r) => [r.id, r.service_id])]) {
    const providerId = providerOf.get(serviceId);
    if (providerId) targets.set(sourceId, { providerId, serviceId });
  }
  return targets;
}
