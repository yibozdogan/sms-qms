// Sağlayıcı denetimi ve bulgusunun etiketleri, takvim ve özet hesapları. Veritabanına dokunmaz.
import { latestReschedule, type AuditStatus, type ChecklistResult } from "@/lib/audits/labels";
import type { Level } from "@/lib/findings/labels";
import type { Method, ProviderStatus } from "./labels";

export const PURPOSE_LABEL = { ilk: "İlk değerlendirme", periyodik: "Periyodik", plansiz: "Plansız", takip: "Takip" } as const;
export type Purpose = keyof typeof PURPOSE_LABEL;
export const AUDIT_METHODS = ["yerinde", "uzaktan", "yazili"] as const;
export type AuditMethod = (typeof AUDIT_METHODS)[number];

export const UNSCHEDULED_LABEL: Record<string, string> = {
  emniyet: "Emniyet olayı veya emniyet raporu",
  tekrar: "Tekrarlayan bulgu veya olumsuz F-FO-024 bildirimi",
  onay_degisikligi: "Hizmet sağlayıcının onayında değişiklik",
  yeni_ucak_yetki: "Yeni hava aracı veya yeni yetki",
  shgm_itirazi: "SHGM'nin rapora itirazı",
};
export const CANCEL_LABEL: Record<string, string> = {
  sozlesme_iptali: "Sözleşme iptal edildi",
  surec_kaldirildi: "Süreç durduruldu veya kaldırıldı",
  mucbir_sebep: "Mücbir sebep",
};

/** F-QM-013 Bölüm 5 satırları; aynı anahtarları check_report_data ister. */
export const REPORT_CHECKS = [
  ["approval_valid", "Onay / ruhsat geçerli"],
  ["scope_covers", "Onayın kapsamı sözleşmeli faaliyeti ve Challenger 650'yi kapsıyor"],
  ["audit_right", "Sözleşmede MMA Havacılık'ın denetim ve erişim hakkı var"],
  ["authority_right", "Sözleşmede SHGM'nin erişim hakkı var (onaysız hizmet sağlayıcıda zorunlu)"],
  ["closure_terms", "Sözleşmede bulguların P-QM-007 sürelerinde kapatılması hükmü var"],
  ["approval_notice", "Sözleşmede onay değişikliği, askıya alma veya iptalin derhal bildirilmesi hükmü var"],
  ["safety_notice", "Sözleşmede emniyet olaylarının ve tehlikelerin bildirilmesi hükmü var"],
] as const;
export const CHECK_ANSWERS = [["evet", "Evet"], ["hayir", "Hayır"], ["uygun_degil", "Uyg. değil"]] as const;
export type ReportData = {
  representatives?: string; auditors?: string; expert?: string; documents?: string; relied_report?: string; technical_result?: string;
  checks?: Partial<Record<(typeof REPORT_CHECKS)[number][0], string>>;
};

/** Bu kayıt için planlanabilecek denetim türleri; aynı kural audits_guard_provider içinde zorlanır. */
export function planPurposes(r: { status: ProviderStatus | null; tier: number }): Purpose[] {
  if (r.tier === 3 || r.status === "cikarildi" || r.status === "kullanilmaz") return [];
  return r.status ? ["periyodik", "plansiz", "takip"] : ["ilk"];
}

export type AuditRow = {
  id: string; number: string; title: string; provider_service_id: string; purpose: Purpose; method: AuditMethod; status: AuditStatus;
  planned_date: string; original_planned_date: string; performed_on: string | null; lead_auditor_id: string; lead_auditor_name: string; finding_count: number;
};
export const AUDIT_ROW_COLUMNS =
  "id, number, title, provider_service_id, purpose, method, status, planned_date, original_planned_date, performed_on, lead_auditor_id, lead_auditor_name, finding_count";

export type Phase = "planlandi" | "suruyor" | "tamamlandi" | "gecikti" | "iptal";
export const PHASE_LABEL: Record<Phase, string> = {
  planlandi: "Planlandı", suruyor: "Bugün / sürüyor", tamamlandi: "Tamamlandı", gecikti: "Gecikti", iptal: "İptal",
};

/** Takvimdeki durum. 3 aylık yeniden planlama süresi geçmişse yeni tarih verilse de gecikme işareti kalır. */
export function auditPhase(a: Pick<AuditRow, "status" | "planned_date" | "original_planned_date">, today: string): Phase {
  if (a.status === "iptal") return "iptal";
  if (a.status === "raporlandi") return "tamamlandi";
  if (a.status !== "planlandi") return "suruyor";
  if (a.planned_date < today || latestReschedule(a.original_planned_date) < today) return "gecikti";
  return a.planned_date === today ? "suruyor" : "planlandi";
}

/** Tarihin verilen yıldaki ay sırası (0-11); başka yıldaysa null. */
export function monthIn(year: number, date: string | null): number | null {
  return date && Number(date.slice(0, 4)) === year ? Number(date.slice(5, 7)) - 1 : null;
}

export type AuditItem = { sort_order: number; result: ChecklistResult | null; evidence_note: string | null; proposed_level: Level | null; finding_id: string | null };

/** Ardışık maddeleri bölüm başlığına göre toplar; sırayı değiştirmez. */
export function bySection<T extends { section?: string | null }>(items: T[]): { title: string | null; items: T[] }[] {
  const groups: { title: string | null; items: T[] }[] = [];
  for (const i of items) {
    const title = i.section ?? null;
    if (groups.length > 0 && groups.at(-1)!.title === title) groups.at(-1)!.items.push(i);
    else groups.push({ title, items: [i] });
  }
  return groups;
}

/** Maddenin eksiği; tamamsa null. Aynı kural finish_provider_audit içinde zorlanır. */
export function itemGap(i: Pick<AuditItem, "result" | "evidence_note" | "proposed_level">): string | null {
  if (!i.result) return "Yanıt seçilmedi";
  if (i.result === "uygun") return null;
  if (!i.evidence_note?.trim()) return i.result === "uygunsuz" ? "Bulguyu yazın" : "Gerekçe yazın";
  return i.result === "uygunsuz" && !i.proposed_level ? "Bulgu seviyesini seçin" : null;
}

/** Yanıtların sayımı. S uygun sayılmaz; kanıtsız "Uygun" ayrıca gösterilir. */
export function answerSummary(items: { result: string | null; note: string | null; files: number }[]) {
  const n = (r: string) => items.filter((i) => i.result === r).length;
  return {
    total: items.length, uygun: n("uygun"), uygunsuz: n("uygunsuz"), uygulanmaz: n("uygulanmaz"), sorulmadi: n("sorulmadi"),
    kanitsiz: items.filter((i) => i.result === "uygun" && !i.note?.trim() && i.files === 0).length,
  };
}

/** Denetim sonucu elle seçilmez; en ağır bulgudan çıkar. */
export function auditOutcome(levels: Level[]): string {
  if (levels.includes("seviye_1")) return "Seviye 1 bulgu var";
  if (levels.includes("seviye_2")) return "Seviye 2 bulgu var";
  return levels.length > 0 ? "Yalnız gözlem var" : "Bulgu yok";
}

const days = (d: string) => Date.UTC(Number(d.slice(0, 4)), Number(d.slice(5, 7)) - 1, Number(d.slice(8, 10))) / 86_400_000;
/** Bulgu kartındaki kalan süre. */
export function remainingText(f: { status: string; due_date: string | null; awaiting_delivery: boolean }, today: string): string {
  if (f.status === "kapandi") return "Kapandı";
  if (f.awaiting_delivery) return "Teslim teyidi bekleniyor";
  if (!f.due_date) return "Süre verilmez";
  const left = days(f.due_date) - days(today);
  if (left < 0) return `${-left} gün gecikti`;
  return left === 0 ? "Bugün son gün" : `${left} gün kaldı`;
}

/** Statü kararına dayanak olabilecek denetim: Onaylı kararında yazılı denetim sayılmaz. */
export const supportsDecision = (method: Method | null, target: string) => target !== "onayli" || method === "yerinde" || method === "uzaktan";
