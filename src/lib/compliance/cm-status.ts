// Uyum matrisi satırlarına Compliance Monitoring özeti (denetim ve bulgu). Saf işlevler: veritabanına dokunmaz.

export type CmStatus = {
  regulation_code: string;
  ref: string;
  checked_count: number;
  last_checked_on: string | null;
  nonconform_count: number;
  finding_count: number;
  open_finding_count: number;
  overdue_finding_count: number;
};

export const CM_FILTERS = ["acik_bulgu", "denetlendi", "denetlenmedi"] as const;
export type CmFilter = (typeof CM_FILTERS)[number];
export const CM_FILTER_LABEL: Record<CmFilter, string> = {
  acik_bulgu: "Açık bulgusu olan",
  denetlendi: "Denetimde kontrol edilmiş",
  denetlenmedi: "Henüz denetlenmemiş",
};

/** Matris satırı (belge = mevzuat kodu, ref = madde numarası) ile veritabanı satırının ortak anahtarı. */
export const cmKey = (code: string, ref: string) => `${code}\u0000${ref}`;

export function indexCmStatus(rows: CmStatus[]): Map<string, CmStatus> {
  return new Map(rows.map((r) => [cmKey(r.regulation_code, r.ref), { ...r, checked_count: Number(r.checked_count),
    nonconform_count: Number(r.nonconform_count), finding_count: Number(r.finding_count),
    open_finding_count: Number(r.open_finding_count), overdue_finding_count: Number(r.overdue_finding_count) }]));
}

export function parseCmFilter(v: string | string[] | undefined): CmFilter | null {
  const s = Array.isArray(v) ? v[0] : v;
  return s && (CM_FILTERS as readonly string[]).includes(s) ? (s as CmFilter) : null;
}

export function applyCmFilter<T extends { belge: string; ref: string }>(items: T[], index: Map<string, CmStatus>, f: CmFilter | null): T[] {
  if (!f) return items;
  return items.filter((it) => {
    const s = index.get(cmKey(it.belge, it.ref));
    if (f === "acik_bulgu") return !!s && s.open_finding_count > 0;
    if (f === "denetlendi") return !!s && s.checked_count > 0;
    return !s || s.checked_count === 0;
  });
}
