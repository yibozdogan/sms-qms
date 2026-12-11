// Claude'un ayrıştırdığı mevzuat dosyasının biçimi ve kontrolü. Veritabanına dokunmaz; betikler ve testler kullanır.

export const REGULATION_KINDS = ["yonetmelik", "talimat", "genelge", "diger"] as const;
export const REGULATION_PHASES = ["faz_1a", "faz_1b", "faz_2", "kapsam_disi"] as const;
export const SOURCE_PREFIX = "/A000_Aeroglobe/10_Mevzuat/";

export type RegulationKind = (typeof REGULATION_KINDS)[number];
export type RegulationPhase = (typeof REGULATION_PHASES)[number];

export type RequirementInput = { ref: string; heading?: string; body: string; parent_ref?: string };

export type RegulationFile = {
  authority: { code: string; name: string };
  regulation: { code: string; title: string; kind: RegulationKind; phase: RegulationPhase };
  revision: { label: string; published_on?: string; effective_on: string; source_path: string };
  requirements: RequirementInput[];
};

export type ValidationResult = { ok: true; value: RegulationFile } | { ok: false; errors: string[] };

export type PreviousRequirement = { id: string; ref: string; body: string };
export type PlannedRequirement = RequirementInput & {
  predecessor_id: string | null;
  change: "new" | "modified" | "unchanged";
};

const DATE = /^\d{4}-\d{2}-\d{2}$/;

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function isText(v: unknown): v is string {
  return typeof v === "string" && v.trim() !== "";
}

function isDate(v: unknown): v is string {
  if (typeof v !== "string" || !DATE.test(v)) return false;
  const d = new Date(`${v}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v;
}

export function validateRegulationFile(raw: unknown): ValidationResult {
  if (!isObject(raw)) return { ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] };
  const errors: string[] = [];
  const { authority, regulation, revision, requirements } = raw;

  if (!isObject(authority) || !isText(authority.code) || !/^[A-Z0-9-]+$/.test(authority.code) || !isText(authority.name)) {
    errors.push("authority: code (büyük harf, rakam, tire) ve name zorunlu");
  }

  if (!isObject(regulation) || !isText(regulation.code) || !isText(regulation.title)) {
    errors.push("regulation: code ve title zorunlu");
  } else {
    if (!REGULATION_KINDS.includes(regulation.kind as RegulationKind)) {
      errors.push(`regulation.kind şunlardan biri olmalı: ${REGULATION_KINDS.join(", ")}`);
    }
    if (!REGULATION_PHASES.includes(regulation.phase as RegulationPhase)) {
      errors.push(`regulation.phase şunlardan biri olmalı: ${REGULATION_PHASES.join(", ")}`);
    }
  }

  if (!isObject(revision) || !isText(revision.label)) {
    errors.push("revision.label zorunlu");
  } else {
    if (!isDate(revision.effective_on)) errors.push("revision.effective_on YYYY-AA-GG biçiminde geçerli bir tarih olmalı");
    if (revision.published_on !== undefined && !isDate(revision.published_on)) {
      errors.push("revision.published_on YYYY-AA-GG biçiminde geçerli bir tarih olmalı");
    }
    if (!isText(revision.source_path) || !revision.source_path.startsWith(SOURCE_PREFIX)) {
      errors.push(`revision.source_path ${SOURCE_PREFIX} ile başlamalı`);
    } else if (revision.source_path.split("/").includes("..")) {
      errors.push("revision.source_path '..' yol bölümü içeremez");
    }
  }

  if (!Array.isArray(requirements) || requirements.length === 0) {
    errors.push("requirements en az bir madde içermeli");
  } else {
    const seen = new Set<string>();
    requirements.forEach((r: unknown, i) => {
      const at = `requirements[${i}]`;
      if (!isObject(r) || !isText(r.ref) || !isText(r.body)) {
        errors.push(`${at}: ref ve body zorunlu`);
        return;
      }
      if (r.heading !== undefined && typeof r.heading !== "string") errors.push(`${at}: heading metin olmalı`);
      if (r.ref !== r.ref.trim()) errors.push(`${at}: ref başında veya sonunda boşluk olamaz`);
      if (seen.has(r.ref)) errors.push(`${at}: '${r.ref}' tekrar ediyor`);
      if (typeof r.parent_ref === "string" && r.parent_ref !== r.parent_ref.trim()) {
        errors.push(`${at}: parent_ref başında veya sonunda boşluk olamaz`);
      } else if (r.parent_ref !== undefined && (!isText(r.parent_ref) || !seen.has(r.parent_ref))) {
        errors.push(`${at}: parent_ref '${String(r.parent_ref)}' daha önce tanımlanmış bir madde olmalı`);
      }
      seen.add(r.ref);
    });
  }

  if (errors.length > 0) return { ok: false, errors };
  return { ok: true, value: raw as unknown as RegulationFile };
}

export function normalizeBody(s: string): string {
  return s.replace(/\s+/g, " ").trim();
}

// Önceki yürürlükteki revizyonla aynı referansa sahip madde öncül sayılır; metin (boşluklar hariç) aynıysa "unchanged".
export function planRequirements(previous: PreviousRequirement[], next: RequirementInput[]): PlannedRequirement[] {
  const byRef = new Map(previous.map((p) => [p.ref, p]));
  return next.map((r) => {
    const prev = byRef.get(r.ref);
    if (!prev) return { ...r, predecessor_id: null, change: "new" as const };
    const change = normalizeBody(prev.body) === normalizeBody(r.body) ? ("unchanged" as const) : ("modified" as const);
    return { ...r, predecessor_id: prev.id, change };
  });
}

export function removedRefs(previous: PreviousRequirement[], next: RequirementInput[]): string[] {
  const refs = new Set(next.map((r) => r.ref));
  return previous.filter((p) => !refs.has(p.ref)).map((p) => p.ref);
}
