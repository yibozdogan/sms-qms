// Denetim modülünün etiketleri ve saf yardımcıları. Veritabanına dokunmaz.

export const AUDIT_TYPES = ["planli", "plansiz", "takip", "tedarikci"] as const;
export type AuditType = (typeof AUDIT_TYPES)[number];
export const AUDIT_TYPE_LABEL: Record<AuditType, string> = {
  planli: "Planlı",
  plansiz: "Plansız / habersiz",
  takip: "Takip denetimi",
  tedarikci: "Tedarikçi denetimi",
};
/** İç denetim ekranından planlanan türler; sağlayıcı denetimi Tedarikçi denetimi sekmesinden planlanır. */
export const INTERNAL_AUDIT_TYPES = ["planli", "plansiz", "takip"] as const;

export const AUDIT_STATUSES = ["planlandi", "yurutuluyor", "tamamlandi", "onay_bekliyor", "raporlandi", "iptal"] as const;
export type AuditStatus = (typeof AUDIT_STATUSES)[number];
export const AUDIT_STATUS_LABEL: Record<AuditStatus, string> = {
  planlandi: "Planlandı",
  yurutuluyor: "Yürütülüyor",
  tamamlandi: "Rapor yazılıyor",
  onay_bekliyor: "Rapor onay bekliyor",
  raporlandi: "Raporlandı",
  iptal: "İptal",
};

export const CHECKLIST_RESULTS = ["uygun", "uygunsuz", "uygulanmaz", "gozlem"] as const;
/** Sağlayıcı denetiminin yanıtları, CL-QM listelerindeki sırayla. Gözlem ayrı kayıttır. */
export const PROVIDER_RESULTS = ["uygun", "uygunsuz", "uygulanmaz", "sorulmadi"] as const;
export type ProviderResult = (typeof PROVIDER_RESULTS)[number];
export type ChecklistResult = (typeof CHECKLIST_RESULTS)[number] | ProviderResult;
export const CHECKLIST_RESULT_LABEL: Record<ChecklistResult, string> = {
  uygun: "Uygun",
  uygunsuz: "Uygunsuz",
  uygulanmaz: "Uygulanmaz",
  gozlem: "Gözlem",
  sorulmadi: "Sorulmadı",
};
/** Bu yanıtlar raporlanmadan önce bir bulguya bağlanmalı (report_audit ile aynı kural). */
export const NEEDS_FINDING: readonly ChecklistResult[] = ["uygunsuz", "gozlem"];

/** Satır Uygunsuz/Gözlem ise ve henüz bulguya bağlı değilse bulgu açılmalıdır. */
export function needsFinding(result: string | null | undefined, findingId: string | null | undefined): boolean {
  return !!result && (NEEDS_FINDING as readonly string[]).includes(result) && !findingId;
}

/** Denetimdeki bir form satırı için bulgu açma formunun adresi. */
export function findingFormUrl(auditId: string, itemId: string): string {
  return `/bulgular/yeni?denetim=${encodeURIComponent(auditId)}&soru=${encodeURIComponent(itemId)}`;
}

/** Bulgu açıldıktan sonra dönülecek denetim satırı. */
export function auditRowUrl(auditId: string, itemId: string): string {
  return `/denetim/${encodeURIComponent(auditId)}#satir-${encodeURIComponent(itemId)}`;
}

export const INTERVAL_STATUS_LABEL: Record<string, string> = {
  never: "Hiç denetlenmedi",
  overdue: "24 ay sınırı aşıldı",
  due_soon: "Sınıra 60 günden az",
  ok: "Süresinde",
};

/** 3 ay kuralı (SHT-UYUMLULUK İZLEME 9(4)): ilk planlanan tarihten en geç 3 ay sonrası, 'YYYY-MM-DD'. */
export function latestReschedule(originalPlanned: string): string {
  const [y, m, d] = originalPlanned.split("-").map(Number);
  const target = new Date(Date.UTC(y, m - 1 + 3, 1));
  const lastDay = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate();
  target.setUTCDate(Math.min(d, lastDay));
  return target.toISOString().slice(0, 10);
}

/** Rapor öncesi eksikler: yanıtsız sorular ve bulguya bağlanmamış uygunsuzluk/gözlemler. */
export function reportBlockers(items: { result: string | null; finding_id: string | null }[]): { unanswered: number; unlinked: number } {
  let unanswered = 0;
  let unlinked = 0;
  for (const i of items) {
    if (!i.result) unanswered += 1;
    else if ((NEEDS_FINDING as readonly string[]).includes(i.result) && !i.finding_id) unlinked += 1;
  }
  return { unanswered, unlinked };
}
