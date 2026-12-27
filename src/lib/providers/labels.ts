// Hizmet sağlayıcı modülünün etiketleri ve saf yardımcıları. Veritabanına dokunmaz.
import { formatDate } from "@/lib/format";

export const SERVICE_TYPES = ["bakim", "simulator", "egitim", "yer_hizmeti", "fbo", "dispatch"] as const;
export type ServiceType = (typeof SERVICE_TYPES)[number];
export const SERVICE_TYPE_LABEL: Record<ServiceType, string> = {
  bakim: "Bakım (MRO)",
  simulator: "Simülatör (FSTD)",
  egitim: "Eğitim",
  yer_hizmeti: "Yer hizmetleri",
  fbo: "FBO",
  dispatch: "Uçuş planlama (dispatch)",
};
export const STATION_SERVICES: readonly ServiceType[] = ["yer_hizmeti", "fbo"];

export type ProviderStatus = "onayli" | "kosullu" | "askida" | "kullanilmaz" | "cikarildi";
export const PROVIDER_STATUS_LABEL: Record<ProviderStatus, string> = {
  onayli: "Onaylı",
  kosullu: "Koşullu",
  askida: "Askıda",
  kullanilmaz: "Kullanılmaz (Kademe 3)",
  cikarildi: "Listeden çıkarıldı",
};
export const statusLabel = (s: ProviderStatus | null) => (s ? PROVIDER_STATUS_LABEL[s] : "Aday");

export const APPROVAL_STATE_LABEL = {
  otorite_onayli: "Otorite onaylı",
  onaysiz: "Onaysız (MMA onayı altında)",
} as const;
export const TIER_LABEL: Record<number, string> = {
  1: "Kademe 1 – Ana üs",
  2: "Kademe 2 – Düzenli dış istasyon",
  3: "Kademe 3 – Seyrek dış istasyon",
};
export const METHOD_LABEL = { yerinde: "Yerinde", uzaktan: "Uzaktan", yazili: "Yazılı", rapor: "Rapor esas alınır" } as const;
export type Method = keyof typeof METHOD_LABEL;
export const CHECK_METHOD_LABEL: Record<string, string> = { otorite_sitesi: "Otorite sitesi", yazisma: "Yazışma" };
export const OPERATION_DECISION_LABEL: Record<string, string> = {
  karar_surer: "Direktör'ün kararı sürer",
  gecici_onlem: "Geçici önlemle hizmet alınır",
  aski_kalkar: "Askı kaldırılır",
};

/** Hizmeti kayıt girildiği an durduran nedenler; aynı kodları provider_incidents ve provider_service_blocks kullanır. */
export const INCIDENT_LABEL: Record<string, string> = {
  onay_askida: "Onay askıya alındı",
  onay_iptal: "Onay iptal edildi",
  kapsam_disi: "Hizmet onay kapsamı dışına çıktı",
  erisim_reddi: "Denetime veya SHGM erişimine izin verilmedi",
  emniyet_olayi: "Ciddi emniyet olayı",
};

export const DOCUMENT_TYPE_LABEL: Record<string, string> = {
  onay: "Onay / ruhsat",
  teyit: "Onay teyidi",
  sozlesme: "Sözleşme",
  shgm_onayi: "SHGM onayı",
  ic_onay: "İç onay",
  degerlendirme: "Değerlendirme",
  rapor: "Esas alınan rapor",
  f_fo_024: "F-FO-024",
  risk: "Risk değerlendirmesi",
  f_qm_012: "F-QM-012 (doldurulmuş)",
  duzeltici_faaliyet: "Düzeltici faaliyet",
  diger: "Diğer",
};
/** Tek başına eklenebilen türler; ötekiler kendi kaydıyla birlikte yüklenir. */
export const FREE_DOCUMENT_TYPES = ["ic_onay", "degerlendirme", "diger"] as const;
export const DOCUMENT_STATE_LABEL: Record<string, string> = { guncel: "Güncel", eski: "Eski sürüm", hatali: "Hatalı yükleme" };

export type Approval = { id: string; name: string; authority: string; number: string; scope: string | null; valid_until: string | null; required: boolean };

/** provider_register görünümünün satırı. */
export type RegisterRow = {
  id: string; provider_id: string; name: string; country: string; city: string; station: string | null; service_type: ServiceType; scope: string;
  area_code: string; manager_id: string; manager_name: string; approval_state: keyof typeof APPROVAL_STATE_LABEL; tier: number;
  status: ProviderStatus | null; status_on: string | null; last_event_id: string | null; temporary_measure: boolean; waived_blocks: string[];
  contract_no: string | null; contract_date: string | null; internal_approval_no: string | null; contract_ends_on: string | null;
  contract_needs_authority: boolean; contract_authority_approved_on: string | null; service_started_on: string | null; note: string | null;
  blocks: string[]; listed: boolean; status_note: string | null; status_article: string | null; follow_up_on: string | null; decided_as: string | null;
  awaits_operation_decision: boolean; last_evaluated_on: string | null; last_evaluation_method: Method | null; last_report_no: string | null;
  next_evaluation_on: string | null; approvals: Approval[]; report_relied_on: string | null;
  open_findings: string[]; next_audit_id: string | null; next_audit_number: string | null; next_audit_on: string | null; interval_extended: boolean;
};

/** Veritabanının "Yeni hizmet alınmaz" neden kodunu okunur metne çevirir. */
export function blockText(block: string, approvals: Approval[]): string {
  const [code, id] = block.split(":");
  if (code === "sozlesme_onayi") return "Sözleşme SHGM onayında";
  if (code === "seviye_1") return "Seviye 1 bulgu açık";
  if (code === "onay_yok") return "Onay belgesi kayıtlı değil";
  if (code in INCIDENT_LABEL) return INCIDENT_LABEL[code];
  const a = approvals.find((x) => x.id === id);
  const name = a ? `${a.name} (${a.authority})` : "Onay";
  if (code === "onay_gecersiz") return `${name} geçersiz`;
  if (code === "onay_suresi") return `${name} süresi ${formatDate(a?.valid_until ?? null)} tarihinde doldu, güncel belge bekleniyor`;
  return "Hizmet alınamaz";
}

export type ListState = { label: "Onaylı listede" | "Aday" | "Hizmet alınmaz"; reason: string | null };

/** Listelerde görünen üç durum (K8) ve nedeni. */
export function listState(r: Pick<RegisterRow, "listed" | "status" | "status_note" | "blocks" | "waived_blocks" | "approvals" | "temporary_measure">): ListState {
  if (r.listed) return { label: "Onaylı listede", reason: r.temporary_measure ? "Geçici önlemle" : null };
  if (!r.status) return { label: "Aday", reason: r.status_note ?? "İlk değerlendirme bekleniyor" };
  if (r.status === "onayli" || r.status === "kosullu") {
    return { label: "Hizmet alınmaz", reason: r.blocks.filter((b) => !r.waived_blocks.includes(b)).map((b) => blockText(b, r.approvals)).join("; ") };
  }
  return { label: "Hizmet alınmaz", reason: r.status_note };
}

export type DecisionOption = { value: ProviderStatus | "aday"; label: string; evaluation: boolean; impact: boolean; followUp: boolean };

const option = (value: DecisionOption["value"], label: string, needs: Partial<DecisionOption> = {}): DecisionOption =>
  ({ value, label, evaluation: false, impact: false, followUp: false, ...needs });

/** Kaydın bugünkü statüsünden verilebilecek kararlar; aynı kural decide_provider_status içinde zorlanır. */
export function decisionOptions(r: Pick<RegisterRow, "status" | "approval_state" | "tier" | "blocks">): DecisionOption[] {
  const options = statusOptions(r);
  // Seviye 1 açıkken hizmeti sürdüren veya açan karar verilemez (P-QM-013 5.9(5)).
  return hasLevel1(r.blocks) ? options.filter((o) => o.value !== "onayli" && o.value !== "kosullu") : options;
}

export const hasLevel1 = (blocks: string[]) => blocks.some((b) => b.startsWith("seviye_1"));

function statusOptions(r: Pick<RegisterRow, "status" | "approval_state" | "tier">): DecisionOption[] {
  const suspend = option("askida", "Askıya alınsın", { impact: true });
  const remove = option("cikarildi", "Listeden çıkarılsın", { impact: true });
  switch (r.status) {
    case null:
      if (r.tier === 3) return [option("kullanilmaz", "Kullanılmaz olarak kaydedilsin", { impact: true })];
      return [
        r.approval_state === "onaysiz"
          ? option("onayli", "Listeye alınsın (Onaylı)", { evaluation: true })
          : option("kosullu", "Listeye alınsın (Koşullu)", { evaluation: true }),
        option("aday", "Listeye alınmasın", { evaluation: true }),
      ];
    case "onayli":
      return [option("kosullu", "Koşullu devam etsin", { followUp: true }), suspend, remove];
    case "kosullu":
      return [option("onayli", "Onaylı olsun", { evaluation: true }), option("kosullu", "Koşullu devam etsin", { followUp: true }), suspend, remove];
    case "askida":
      return [option("kosullu", "Askıdan çıksın (Koşullu)"), option("askida", "Askı sürsün", { impact: true }), remove];
    case "kullanilmaz":
      return [remove];
    case "cikarildi":
      return [];
  }
}

/** provider_suggestions satırı: sistemin önerdiği statü ve yanıt bekleyen bütün nedenler, en ağırı önce. */
export type Suggestion = {
  service_id: string; question: string; target: DecisionOption["value"]; urgent: boolean; rejectable: boolean; audit_id: string | null;
  reasons: { key: string; target: string; reason: string; article: string }[];
};

/** Dini bayramları girilmemiş yılda iş günü hesabı eksik kalır (tasarım Bölüm 11). */
export function missingHolidayYears(holidays: { day: string; religious: boolean }[], today: string): number[] {
  const year = Number(today.slice(0, 4));
  const years = today.slice(5) >= "10-01" ? [year, year + 1] : [year];
  return years.filter((y) => !holidays.some((h) => h.religious && h.day.startsWith(`${y}-`)));
}
