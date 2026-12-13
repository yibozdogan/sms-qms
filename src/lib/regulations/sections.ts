// Madde ref'inden bölüm anahtarı: uygulanabilirlik önerileri bölüm bazında toplu onaylanır. Saf işlev, veritabanına dokunmaz.
export const MAIN_TEXT_SECTION = "Ana metin (maddeler)";

export function sectionOf(ref: string): string {
  const r = ref.trim();
  // EASA AMC/GM blokları ("AMC1 TCO.200(b)", "GM1 TCO.100"): önek atılmış ref'in bölümünün "AMC/GM" karşılığı.
  const amcGm = /^(?:AMC|GM)\d+\s+(\S.*)$/.exec(r);
  if (amcGm) return `AMC/GM ${sectionOf(amcGm[1])}`;
  // İngilizce tüzüklerin maddeleri ("Article 4(1)") de ana metindir.
  if (/^((Ek\s+|Geçici\s+)?Madde|Article)(\s|$|\()/i.test(r)) return MAIN_TEXT_SECTION;
  const annex = /^(Ek-[^\s(.]+)/i.exec(r);
  if (annex) return annex[1];
  // Part-FCL kuralları (SHT-FCL Ek-1: FCL.700(a), FCL.905.TRI): ALT BÖLÜM ref'te yok, kod numarasının yüzler basamağından
  // çıkarılır: FCL.0xx -> "FCL A", FCL.7xx -> "FCL H", FCL.9xx -> "FCL J", FCL.10xx -> "FCL K".
  const fcl = /^FCL\.(\d{3,4})(?=[.(\s]|$)/.exec(r);
  if (fcl) return `FCL ${"ABCDEFGHIJK"[Math.floor(Number(fcl[1]) / 100)] ?? fcl[1]}`;
  // EASA tarzı kodlar: ilk iki noktalı bölüm (ORO.GEN.200(a) -> ORO.GEN, CAT.POL.A.105 -> CAT.POL).
  const easa = /^([A-Z]{2,}[0-9]*)\.([A-Z][A-Z0-9-]*)(?=[.(\s]|$)/.exec(r);
  if (easa) return `${easa[1]}.${easa[2]}`;
  // Bölüm kodu olmadan numaralı kurallar (Part-TCO: TCO.200(a)) tek bölümdür: "TCO".
  const part = /^([A-Z]{2,})\.\d/.exec(r);
  if (part) return part[1];
  // 14 CFR bölümleri ("§ 129.7(a)") kendi bölümünü anahtar alır; Subpart ref'ten çıkarılamaz.
  const head = r.split("(")[0].trim();
  return head || r;
}

export type SectionSummary = {
  key: string;
  ids: string[]; // yalnız karar bekleyen ve önerisi olan satırlar
  applicable: number;
  notApplicable: number;
};

type SuggestionRow = { id: string; ref: string; applicability: string; applicability_suggestion: string | null };

// Bölümleri ilk görüldükleri sırayla (belge sırası) döndürür; yalnız onay bekleyen önerisi olan bölümler.
export function pendingSections(rows: SuggestionRow[]): SectionSummary[] {
  const map = new Map<string, SectionSummary>();
  for (const r of rows) {
    if (r.applicability !== "undetermined" || !r.applicability_suggestion) continue;
    const key = sectionOf(r.ref);
    let s = map.get(key);
    if (!s) map.set(key, (s = { key, ids: [], applicable: 0, notApplicable: 0 }));
    s.ids.push(r.id);
    if (r.applicability_suggestion === "not_applicable") s.notApplicable++;
    else s.applicable++;
  }
  return [...map.values()];
}
