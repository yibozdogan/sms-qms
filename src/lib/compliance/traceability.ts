// El kitabı ↔ mevzuat izlenebilirlik baseline'ının biçimi ve süzme yardımcıları. Dosya okumaz, veritabanına dokunmaz.

export const CELL_STATES = ["yesil", "acik_yesil", "sari", "kirmizi"] as const;
export type CellState = (typeof CELL_STATES)[number];

export const ITEM_STATES = ["karsilaniyor", "kismen", "konu_var", "eksik", "atif_yok"] as const;
export type ItemState = (typeof ITEM_STATES)[number];

export const ITEM_STATE_LABEL: Record<ItemState, string> = {
  karsilaniyor: "Karşılanıyor",
  kismen: "Kısmen / dolaylı",
  konu_var: "Konu var, atıf yok",
  eksik: "Eksik",
  atif_yok: "El kitabı atfı yok",
};

export const CELL_STATE_LABEL: Record<CellState, string> = {
  yesil: "Atıfla karşılanıyor",
  acik_yesil: "Kısmi / dolaylı atıf",
  sari: "Konu var, atıf yok",
  kirmizi: "Eksik — eklenmeli",
};

export const COVERAGE_KIND_LABEL: Record<string, string> = {
  tam: "tam",
  "kısmi": "yalnız alt fıkra",
  "dolaylı": "temel kurala (IR) atıf",
  konu: "konu var, atıf yok",
};

export type Place = { dokuman: string; bolum: string; baslik: string; yer: "matris" | "govde" | "icerik"; atif: string; metin: string };
export type Coverage = { durum: CellState; yerler: [number, string][] };
export type TraceItem = {
  belge: string;
  slug: string;
  ref: string;
  baslik: string;
  oneri: string | null;
  durum: ItemState;
  not: string;
  kapsama: Record<string, Coverage>;
};
export type Baseline = {
  meta: { baseline: string; kolonlar: string[]; kaynak: string; [k: string]: unknown };
  yerler: Place[];
  items: TraceItem[];
};

export type ResolvedPlace = Place & { tur: string };

export function placesOf(baseline: Baseline, cov: Coverage): ResolvedPlace[] {
  return cov.yerler.flatMap(([i, tur]) => {
    const p = baseline.yerler[i];
    return p ? [{ ...p, tur }] : [];
  });
}

/** Hücrede gösterilecek kısa metin: tekrarsız bölüm numaraları (prosedürlerde doküman adıyla). */
export function cellLabel(column: string, places: ResolvedPlace[], max = 40): string {
  const secs = [...new Set(places.map((p) => (column === "Prosedürler" ? `${p.dokuman} ${p.bolum}` : p.bolum).trim()))].filter(Boolean);
  const text = secs.join(", ");
  if (text.length <= max) return text || "✓";
  const cut = text.slice(0, max);
  return `${cut.slice(0, Math.max(cut.lastIndexOf(","), 0)) || cut} …`;
}

export type Filters = { durum: ItemState | null; kolon: string | null; belge: string | null; q: string };

function pick(v: string | string[] | undefined): string {
  return (Array.isArray(v) ? v[0] : v)?.trim() ?? "";
}

export function parseFilters(params: Record<string, string | string[] | undefined>, columns: string[], docs: string[]): Filters {
  const durum = pick(params.durum);
  const kolon = pick(params.kolon);
  const belge = pick(params.belge);
  return {
    durum: (ITEM_STATES as readonly string[]).includes(durum) ? (durum as ItemState) : null,
    kolon: columns.includes(kolon) ? kolon : null,
    belge: docs.includes(belge) ? belge : null,
    q: pick(params.q).slice(0, 100),
  };
}

const CELL_TO_ITEM: Record<CellState, ItemState> = { yesil: "karsilaniyor", acik_yesil: "kismen", sari: "konu_var", kirmizi: "eksik" };

/** Maddenin durumu; el kitabı seçiliyse yalnız o el kitabının kolonuna göre. */
export function stateOf(it: TraceItem, kolon: string | null): ItemState {
  if (!kolon) return it.durum;
  const cov = it.kapsama[kolon];
  return cov ? CELL_TO_ITEM[cov.durum] : "atif_yok";
}

/** El kitabı süzgeci satırları elemez: tüm maddeler kalır, durum o el kitabına göre hesaplanır, tablo yalnız o kolonu gösterir. */
export function filterItems(items: TraceItem[], f: Filters): TraceItem[] {
  const q = f.q.toLocaleLowerCase("tr");
  return items.filter(
    (it) =>
      (!f.durum || stateOf(it, f.kolon) === f.durum) &&
      (!f.belge || it.belge === f.belge) &&
      (!q || `${it.ref} ${it.baslik}`.toLocaleLowerCase("tr").includes(q)),
  );
}

export function countByState(items: TraceItem[], kolon: string | null = null): Record<ItemState, number> {
  const out = Object.fromEntries(ITEM_STATES.map((s) => [s, 0])) as Record<ItemState, number>;
  for (const it of items) out[stateOf(it, kolon)] += 1;
  return out;
}

export function documents(items: TraceItem[]): string[] {
  return [...new Set(items.map((i) => i.belge))].sort((a, b) => a.localeCompare(b, "tr"));
}

export function paginate<T>(rows: T[], page: number, size: number): { rows: T[]; page: number; pages: number } {
  const pages = Math.max(1, Math.ceil(rows.length / size));
  const p = Math.min(Math.max(1, Number.isFinite(page) ? Math.floor(page) : 1), pages);
  return { rows: rows.slice((p - 1) * size, p * size), page: p, pages };
}
