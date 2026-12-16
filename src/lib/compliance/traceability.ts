// El kitabı ↔ mevzuat izlenebilirlik baseline'ının biçimi ve süzme yardımcıları. Dosya okumaz, veritabanına dokunmaz.

export const CELL_STATES = ["yesil", "acik_yesil", "sari", "kirmizi", "omb"] as const;
export type CellState = (typeof CELL_STATES)[number];

export const ITEM_STATES = [
  "karsilaniyor", "kismen", "konu_var", "eksik", "omb", "baska", "atif_yok", "idari", "genel", "uygulanmaz", "kapsam_disi",
] as const;
/** El kitabında yer alması beklenmeyen maddeler: uyumsuzluk sayılmaz. */
export const NO_MANUAL_STATES: readonly string[] = ["idari", "genel", "uygulanmaz"];
/** Yalnız tek el kitabı görünümünde anlamlı durumlar. */
export const COLUMN_ONLY_STATES: readonly ItemState[] = ["baska", "kapsam_disi"];
export type ItemState = (typeof ITEM_STATES)[number];

export const ITEM_STATE_LABEL: Record<ItemState, string> = {
  karsilaniyor: "Karşılanıyor",
  kismen: "Kısmen / dolaylı",
  konu_var: "Konu var, atıf yok",
  eksik: "Eksik",
  omb: "OM-B bekleniyor",
  baska: "Başka el kitabında",
  atif_yok: "El kitabı atfı yok",
  idari: "Otorite / idari süreç",
  genel: "Genel hüküm (atıf beklenmez)",
  uygulanmaz: "Operasyon gereği uygulanmaz",
  kapsam_disi: "Bu el kitabının konusu değil",
};

export const CELL_STATE_LABEL: Record<CellState, string> = {
  yesil: "Atıfla karşılanıyor",
  acik_yesil: "Kısmi / dolaylı atıf",
  sari: "Konu var, atıf yok",
  kirmizi: "Eksik — eklenmeli",
  omb: "OM-B konusu — OM-B henüz yok",
};

/** Hücrede kapsama yoksa gösterilecek ek durumlar. */
export const EXTRA_CELL_LABEL = {
  baska: "Bu el kitabının konusu, başka el kitabında karşılanıyor",
  hedef_bos: "Bu el kitabının konusu, atıf yok",
} as const;
export type CellView = { kind: CellState; cov: Coverage } | { kind: "baska"; others: string[] } | { kind: "hedef_bos" } | null;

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
  /** Mevzuatın otoritesi (regulations/data klasörü): shgm, easa, faa, … */
  otorite: string;
  ref: string;
  baslik: string;
  oneri: string | null;
  durum: ItemState;
  not: string;
  /** Maddenin yer alması gereken el kitabı kolonu (analizdeki hedef); idari maddelerde null. */
  hedef: string | null;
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

export type Filters = { durum: ItemState | null; kolon: string | null; belge: string | null; q: string; yetki: string; kapsam: Scope };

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
    yetki: pick(params.yetki) in JURISDICTIONS ? pick(params.yetki) : DEFAULT_JURISDICTION,
    kapsam: (SCOPES as readonly string[]).includes(pick(params.kapsam)) ? (pick(params.kapsam) as Scope) : "atifli",
  };
}

const CELL_TO_ITEM: Record<CellState, ItemState> = { yesil: "karsilaniyor", acik_yesil: "kismen", sari: "konu_var", kirmizi: "eksik", omb: "omb" };
const COVERED: readonly CellState[] = ["yesil", "acik_yesil", "sari"];

/** Maddeyi karşılayan (yeşil/sarı) diğer el kitabı kolonları. */
export function coveredElsewhere(it: TraceItem, kolon: string): string[] {
  return Object.entries(it.kapsama).filter(([c, v]) => c !== kolon && COVERED.includes(v.durum)).map(([c]) => c);
}

/** Bir hücrenin görünümü: kapsama varsa o; yoksa madde bu kolonun konusuysa başka yerde karşılanıyor mu, OM-B mi, boş mu. */
export function cellView(it: TraceItem, kolon: string): CellView {
  const cov = it.kapsama[kolon];
  if (cov) return { kind: cov.durum, cov };
  if (it.hedef !== kolon) return null;
  const others = coveredElsewhere(it, kolon);
  if (others.length > 0) return { kind: "baska", others };
  if (kolon === "OM-B") return { kind: "omb", cov: { durum: "omb", yerler: [] } };
  return { kind: "hedef_bos" };
}

/** Maddenin durumu; el kitabı seçiliyse yalnız o el kitabının kolonuna göre. */
export function stateOf(it: TraceItem, kolon: string | null): ItemState {
  if (!kolon) return it.durum;
  const v = cellView(it, kolon);
  if (!v) return NO_MANUAL_STATES.includes(it.durum) ? it.durum : "kapsam_disi";
  if (v.kind === "baska") return "baska";
  if (v.kind === "hedef_bos") return "atif_yok";
  return CELL_TO_ITEM[v.kind];
}

/** El kitabı süzgeci satırları elemez: tüm maddeler kalır, durum o el kitabına göre hesaplanır, tablo yalnız o kolonu gösterir. */
export function filterItems(items: TraceItem[], f: Filters): TraceItem[] {
  const q = f.q.toLocaleLowerCase("tr");
  const j = JURISDICTIONS[f.yetki] ?? JURISDICTIONS[DEFAULT_JURISDICTION];
  return items.filter(
    (it) =>
      inScope(it, j, f.kapsam, f.kolon) &&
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

// ---- Yetki alanı (jurisdiction): hangi mevzuat asıl, hangisi ikincil, hangisi yabancı otorite.
export type Role = "birincil" | "ikincil" | "yabanci";
export type Jurisdiction = { label: string; birincil: string[]; ikincilSlugPrefixes: string[] };

export const JURISDICTIONS: Record<string, Jurisdiction> = {
  // Türkiye: SHGM/UAB/HMB mevzuatı asıl; EASA Air OPS AMC/GM ve tanımlar SHT-OPS'un ikincil (yorum/kabul edilebilir yöntem) kaynağı;
  // EU/UK TCO, FAA ve DOT kuralları o ülkelere uçarken uygulanan yabancı otorite mevzuatı.
  TR: { label: "Türkiye (SHGM)", birincil: ["shgm", "uab", "hmb"], ikincilSlugPrefixes: ["ear-air-ops-"] },
};
export const DEFAULT_JURISDICTION = "TR";

export const ROLE_LABEL: Record<Role, string> = { birincil: "Birincil", ikincil: "İkincil", yabanci: "Yabancı otorite" };

export function roleOf(it: TraceItem, j: Jurisdiction): Role {
  if (j.birincil.includes(it.otorite)) return "birincil";
  if (j.ikincilSlugPrefixes.some((p) => it.slug.startsWith(p))) return "ikincil";
  return "yabanci";
}

export const SCOPES = ["atifli", "birincil", "tumu"] as const;
export type Scope = (typeof SCOPES)[number];
export const SCOPE_LABEL: Record<Scope, string> = {
  atifli: "Birincil + el kitabının atıf verdiği ikincil/yabancı",
  birincil: "Yalnız birincil mevzuat",
  tumu: "Tüm mevzuat",
};

/** Kapsam süzgeci: birincil her zaman; ikincil/yabancı yalnız el kitabında (seçiliyse o el kitabında) anılıyorsa ya da 'tümü'nde. */
export function inScope(it: TraceItem, j: Jurisdiction, scope: Scope, kolon: string | null): boolean {
  if (scope === "tumu" || roleOf(it, j) === "birincil") return true;
  if (scope === "birincil") return false;
  const covs = kolon ? [it.kapsama[kolon]].filter(Boolean) : Object.values(it.kapsama);
  // Yalnız temel kurala (IR) atıf üzerinden gelen dolaylı kapsama, el kitabının bu ikincil maddeyi andığı anlamına gelmez.
  return covs.some((c) => c.durum !== "kirmizi" && c.durum !== "omb" && c.yerler.some(([, tur]) => tur !== "dolaylı"));
}

const ROLE_ORDER: Record<Role, number> = { birincil: 0, ikincil: 1, yabanci: 2 };
/** Birincil mevzuat önce; aynı roldeki maddelerin sırası korunur. */
export function sortByRole(items: TraceItem[], j: Jurisdiction): TraceItem[] {
  return items.map((it, i) => ({ it, i })).sort((a, b) => ROLE_ORDER[roleOf(a.it, j)] - ROLE_ORDER[roleOf(b.it, j)] || a.i - b.i).map((x) => x.it);
}
