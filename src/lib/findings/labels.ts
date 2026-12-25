// Bulgu modülünün etiketleri ve liste süzgeçleri. Saf işlevler: veritabanına dokunmaz.

export const LEVELS = ["seviye_1", "seviye_2", "gozlem"] as const;
export type Level = (typeof LEVELS)[number];
export const LEVEL_LABEL: Record<Level, string> = { seviye_1: "Seviye 1", seviye_2: "Seviye 2", gozlem: "Gözlem" };

export const SOURCES = ["denetim", "uygunsuzluk_raporu", "otorite_denetimi"] as const;
/** Sağlayıcı bulgusu elle bu listeden seçilmez; denetimden veya firma sayfasından açılır. */
export const ALL_SOURCES = [...SOURCES, "hizmet_saglayici"] as const;
export type Source = (typeof ALL_SOURCES)[number];
export const SOURCE_LABEL: Record<Source, string> = {
  denetim: "İç denetim",
  uygunsuzluk_raporu: "Uygunsuzluk raporu",
  otorite_denetimi: "Otorite denetimi",
  hizmet_saglayici: "Hizmet sağlayıcı",
};

export const STATUSES = ["acik", "cap_onay_bekliyor", "cap_uygulaniyor", "dogrulama_bekliyor", "kapandi"] as const;
export type Status = (typeof STATUSES)[number];
export const STATUS_LABEL: Record<Status, string> = {
  acik: "Açık (CAP bekleniyor)",
  cap_onay_bekliyor: "CAP onay bekliyor",
  cap_uygulaniyor: "CAP uygulanıyor",
  dogrulama_bekliyor: "Uygulama doğrulaması bekliyor",
  kapandi: "Kapandı",
};

export type EffectivenessResult = "etkin" | "etkisiz";
export const EFFECTIVENESS_LABEL: Record<EffectivenessResult, string> = { etkin: "Etkin", etkisiz: "Etkisiz" };

export const CAP_STATUS_LABEL: Record<string, string> = {
  taslak: "Taslak",
  onay_bekliyor: "Onay bekliyor",
  onaylandi: "Onaylandı",
  reddedildi: "Reddedildi",
  uygulandi: "Uygulandı",
};

export const DUE_STATUSES = ["overdue", "due_today", "due_soon", "on_track", "no_due", "closed"] as const;
export type DueStatus = (typeof DUE_STATUSES)[number];
export const DUE_STATUS_LABEL: Record<DueStatus, string> = {
  overdue: "Gecikmiş",
  due_today: "Bugün",
  due_soon: "7 gün içinde",
  on_track: "Zamanında",
  no_due: "Vadesiz",
  closed: "Kapandı",
};

export type ExtensionState = {
  source: string; level: Level; status: Status; due_date: string | null; due_status: DueStatus; hasPending: boolean; hasApproved: boolean;
};

/** Ek süre istenemiyorsa ekranda gösterilecek neden, istenebiliyorsa null. Asıl denetim veritabanındadır (P-QM-007 5.10). */
export function extensionBlocker(s: ExtensionState): string | null {
  if (s.status === "kapandi") return "Bulgu kapandı.";
  if (!s.due_date) return "Vadesiz bulguda ek süre gerekmez.";
  if (s.hasPending) return "Karar bekleyen bir talep var.";
  if (s.source === "otorite_denetimi") return null; // süreyi denetleyen kuruluş belirler (5.9(4))
  if (s.level === "seviye_1") return "Seviye 1 bulguya ek süre verilmez.";
  if (s.hasApproved) return "Ek süre bir kez verilir; bu bulguda kullanıldı.";
  if (s.due_status === "overdue") return "Süre dolduğu için ek süre istenemez.";
  return null;
}

export type FindingFilters = {
  durum: Status | "acik_tumu" | null; seviye: Level | null; vade: DueStatus | null; saha: string | null; kaynak: Source | null;
  /** Uyum matrisinden gelen madde süzgeci: mevzuat kodu ve madde numarası. */
  mevzuat: string | null; madde: string | null;
};

function pick<T extends string>(v: string | string[] | undefined, allowed: readonly T[]): T | null {
  const s = Array.isArray(v) ? v[0] : v;
  return s && (allowed as readonly string[]).includes(s) ? (s as T) : null;
}

/** Varsayılan görünüm: kapanmamış tüm bulgular. */
export function parseFindingFilters(sp: Record<string, string | string[] | undefined>): FindingFilters {
  const durum = pick(sp.durum, [...STATUSES, "acik_tumu", "tumu"] as const);
  const saha = Array.isArray(sp.saha) ? sp.saha[0] : sp.saha;
  const text = (v: string | string[] | undefined) => {
    const t = (Array.isArray(v) ? v[0] : v)?.trim();
    return t ? t.slice(0, 100) : null;
  };
  const mevzuat = text(sp.mevzuat);
  const madde = mevzuat ? text(sp.madde) : null;
  return {
    durum: durum === "tumu" ? null : (durum ?? "acik_tumu"),
    seviye: pick(sp.seviye, LEVELS),
    vade: pick(sp.vade, DUE_STATUSES),
    saha: saha && /^[A-Z0-9-]+$/.test(saha) ? saha : null,
    kaynak: pick(sp.kaynak, ALL_SOURCES),
    mevzuat,
    madde,
  };
}

export type CountRow = { due_status: string; status: string };

/** Pano kartları: kapanmamış bulguların vade durumuna göre sayısı; liste ile aynı satırlardan sayılır. */
export function countOpenByDue(rows: CountRow[]): Record<Exclude<DueStatus, "closed">, number> {
  const out = { overdue: 0, due_today: 0, due_soon: 0, on_track: 0, no_due: 0 };
  for (const r of rows) {
    if (r.status === "kapandi") continue;
    if (r.due_status in out) out[r.due_status as keyof typeof out] += 1;
  }
  return out;
}
