import { describe, expect, it } from "vitest";
import { validateApplicabilityFile } from "./applicability";

const refs = ["Madde 1", "Madde 2"];
const valid = {
  authority_code: "SHGM",
  regulation_code: "SHT-ORNEK",
  revision_label: "Rev.0",
  content_sha256: "a".repeat(64),
  profile_version: "2026-12-1",
  suggester: "uygulanabilirlik ajanı",
  results: [
    { ref: "Madde 1", suggestion: "applicable", note: "Operasyonla ilgili" },
    { ref: "Madde 2", suggestion: "not_applicable", note: "Kargo operasyonu yok" },
  ],
};
const clone = () => JSON.parse(JSON.stringify(valid));
const errorsOf = (raw: unknown) => {
  const r = validateApplicabilityFile(raw, refs);
  return r.ok ? [] : r.errors;
};

describe("validateApplicabilityFile", () => {
  it("geçerli dosyayı kabul eder", () => {
    expect(validateApplicabilityFile(valid, refs).ok).toBe(true);
  });

  it("JSON nesnesi olmayan girdiyi reddeder", () => {
    expect(errorsOf([])).toEqual(["Dosya bir JSON nesnesi olmalı"]);
  });

  it.each(["authority_code", "regulation_code", "revision_label", "profile_version", "suggester"])("%s zorunlu", (key) => {
    const f = clone();
    delete f[key];
    expect(errorsOf(f).join()).toContain("zorunlu");
  });

  it("content_sha256 biçimini denetler", () => {
    const f = clone();
    f.content_sha256 = "xyz";
    expect(errorsOf(f).join()).toContain("content_sha256");
  });

  it("suggestion değerini denetler", () => {
    const f = clone();
    f.results[0].suggestion = "undetermined";
    expect(errorsOf(f).join()).toContain("suggestion");
  });

  it("note boş olamaz", () => {
    const f = clone();
    f.results[0].note = "  ";
    expect(errorsOf(f).join()).toContain("note");
    delete f.results[0].note;
    expect(errorsOf(f).join()).toContain("note");
  });

  it("tekrar eden ref'i reddeder", () => {
    const f = clone();
    f.results.push({ ref: "Madde 1", suggestion: "applicable", note: "tekrar" });
    expect(errorsOf(f).join()).toContain("tekrar ediyor");
  });

  it("eksik ve fazla ref'leri listeler", () => {
    const f = clone();
    f.results = [f.results[0], { ref: "Madde 9", suggestion: "applicable", note: "x" }];
    const e = errorsOf(f).join("\n");
    expect(e).toContain("Eksik maddeler (1): Madde 2");
    expect(e).toContain("Fazla maddeler, revizyonda yok (1): Madde 9");
  });
});
