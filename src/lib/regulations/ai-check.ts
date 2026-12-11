// Bağımsız doğrulama ajanının sonuç dosyası ve insan incelemesi örneklemi. Veritabanına dokunmaz.

export type AiCheckResult = { ref: string; result: "match" | "mismatch"; note?: string };

export type AiCheckFile = {
  authority_code: string;
  regulation_code: string;
  revision_label: string;
  checker: string;
  missing_refs: string[];
  results: AiCheckResult[];
};

export type AiCheckValidation = { ok: true; value: AiCheckFile } | { ok: false; errors: string[] };

export const SAMPLE_RATE = 0.1;
export const SAMPLE_MIN = 3;

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function isText(v: unknown): v is string {
  return typeof v === "string" && v.trim() !== "";
}

export function validateAiCheckFile(raw: unknown, expectedRefs: string[]): AiCheckValidation {
  if (!isObject(raw)) return { ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] };
  const errors: string[] = [];

  if (!isText(raw.authority_code) || !isText(raw.regulation_code) || !isText(raw.revision_label) || !isText(raw.checker)) {
    errors.push("authority_code, regulation_code, revision_label ve checker zorunlu");
  }
  if (!Array.isArray(raw.missing_refs) || !raw.missing_refs.every((r) => typeof r === "string")) {
    errors.push("missing_refs metin listesi olmalı");
  }

  const expected = new Set(expectedRefs);
  const seen = new Set<string>();
  if (!Array.isArray(raw.results)) {
    errors.push("results bir liste olmalı");
  } else {
    raw.results.forEach((r: unknown, i) => {
      const at = `results[${i}]`;
      if (!isObject(r) || !isText(r.ref) || (r.result !== "match" && r.result !== "mismatch")) {
        errors.push(`${at}: ref ve result (match | mismatch) zorunlu`);
        return;
      }
      if (r.result === "mismatch" && !isText(r.note)) errors.push(`${at}: uyumsuz sonuç için note zorunlu`);
      if (!expected.has(r.ref)) errors.push(`${at}: '${r.ref}' bu revizyonda yok`);
      if (seen.has(r.ref)) errors.push(`${at}: '${r.ref}' tekrar ediyor`);
      seen.add(r.ref);
    });
    for (const ref of expectedRefs) if (!seen.has(ref)) errors.push(`'${ref}' için sonuç yok`);
  }

  if (errors.length > 0) return { ok: false, errors };
  return { ok: true, value: raw as unknown as AiCheckFile };
}

// FNV-1a 32 bit: küçük, bağımlılıksız ve deterministik; güvenlik amacı yoktur.
function fnv1a(text: string): number {
  let h = 0x811c9dc5;
  for (const ch of text) {
    h ^= ch.codePointAt(0) ?? 0;
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

// Ajanın uyumlu bulduğu maddelerden insan incelemesine gidecek örneklem. Tohum revizyon id'sidir; betik
// yeniden çalıştırılsa da aynı maddeler seçilir.
export function selectSample(refs: string[], seed: string, rate = SAMPLE_RATE, min = SAMPLE_MIN): string[] {
  const unique = [...new Set(refs)];
  const size = Math.min(unique.length, Math.max(min, Math.ceil(unique.length * rate)));
  return unique
    .map((ref) => ({ ref, h: fnv1a(`${seed}:${ref}`) }))
    .sort((a, b) => a.h - b.h || (a.ref < b.ref ? -1 : a.ref > b.ref ? 1 : 0))
    .slice(0, size)
    .map((x) => x.ref);
}
