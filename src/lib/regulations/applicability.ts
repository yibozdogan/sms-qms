// Uygulanabilirlik öneri dosyası (ajan çıktısı). Veritabanına dokunmaz.
export type ApplicabilitySuggestion = "applicable" | "not_applicable";
export type ApplicabilityResult = { ref: string; suggestion: ApplicabilitySuggestion; note: string };

export type ApplicabilityFile = {
  authority_code: string;
  regulation_code: string;
  revision_label: string;
  content_sha256: string;
  profile_version: string;
  suggester: string;
  results: ApplicabilityResult[];
};

export type ApplicabilityValidation = { ok: true; value: ApplicabilityFile } | { ok: false; errors: string[] };

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function isText(v: unknown): v is string {
  return typeof v === "string" && v.trim() !== "";
}

// Sonuçlar revizyonun HER madde ref'ini tam olarak bir kez kapsamalı; eksik ve fazla ref'ler listelenir.
export function validateApplicabilityFile(raw: unknown, expectedRefs: string[]): ApplicabilityValidation {
  if (!isObject(raw)) return { ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] };
  const errors: string[] = [];

  if (!isText(raw.authority_code) || !isText(raw.regulation_code) || !isText(raw.revision_label)
      || !isText(raw.profile_version) || !isText(raw.suggester)) {
    errors.push("authority_code, regulation_code, revision_label, profile_version ve suggester zorunlu");
  }
  if (typeof raw.content_sha256 !== "string" || !/^[0-9a-f]{64}$/.test(raw.content_sha256)) {
    errors.push("content_sha256 zorunlu (64 karakterlik küçük harf onaltılık)");
  }

  const expected = new Set(expectedRefs);
  const seen = new Set<string>();
  const extra: string[] = [];
  if (!Array.isArray(raw.results)) {
    errors.push("results bir liste olmalı");
  } else {
    raw.results.forEach((r: unknown, i) => {
      const at = `results[${i}]`;
      if (!isObject(r) || !isText(r.ref)) {
        errors.push(`${at}: ref zorunlu`);
        return;
      }
      if (r.suggestion !== "applicable" && r.suggestion !== "not_applicable") {
        errors.push(`${at} ('${r.ref}'): suggestion applicable | not_applicable olmalı`);
      }
      if (!isText(r.note)) errors.push(`${at} ('${r.ref}'): note (kısa gerekçe) zorunlu`);
      if (!expected.has(r.ref)) extra.push(r.ref);
      if (seen.has(r.ref)) errors.push(`${at}: '${r.ref}' tekrar ediyor`);
      seen.add(r.ref);
    });
    const missing = expectedRefs.filter((ref) => !seen.has(ref));
    if (missing.length > 0) errors.push(`Eksik maddeler (${missing.length}): ${missing.join(", ")}`);
    if (extra.length > 0) errors.push(`Fazla maddeler, revizyonda yok (${extra.length}): ${extra.join(", ")}`);
  }

  if (errors.length > 0) return { ok: false, errors };
  return { ok: true, value: raw as unknown as ApplicabilityFile };
}
