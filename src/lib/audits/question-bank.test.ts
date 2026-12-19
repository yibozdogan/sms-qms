import { readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { missingRefs, refKey, validateBankFile, type BankFile } from "./question-bank";

const valid = {
  title: "Test bankası",
  questions: [
    {
      key: "SMS-01", topic: "SMS", section: "Politika", sort_order: 1, question: "Politika imzalı mı?",
      refs: [
        { authority: "SHGM", regulation: "SHT-SMS", ref: "Madde 7" },
        { authority: "EASA", regulation: "EAR-ORO", ref: "ORO.GEN.200(a)(2)", note: "Yıllık gözden geçirme" },
      ],
    },
    { key: "ERP-01", topic: "ERP", sort_order: 1, question: "ERP tatbik ediliyor mu?", refs: [{ authority: "SHGM", regulation: "SHT-SMS", ref: "Ek-5(4)" }] },
  ],
};
const clone = () => JSON.parse(JSON.stringify(valid));
const errorsOf = (raw: unknown) => {
  const r = validateBankFile(raw);
  return r.ok ? [] : r.errors;
};

describe("validateBankFile", () => {
  it("geçerli dosyayı kabul eder; bir soru farklı otoritelerden referans alabilir", () => {
    expect(validateBankFile(valid).ok).toBe(true);
  });
  it("tekrarlayan anahtarı ve aynı konuda tekrarlayan sırayı reddeder", () => {
    const d = clone();
    d.questions[1].key = "SMS-01";
    d.questions[1].topic = "SMS";
    expect(errorsOf(d)).toEqual(expect.arrayContaining([expect.stringContaining("key tekrar ediyor"), expect.stringContaining("sort_order tekrar ediyor")]));
  });
  it("referanssız soruyu ve aynı referansı iki kez reddeder", () => {
    const d = clone();
    d.questions[0].refs.push({ ...d.questions[0].refs[0] });
    d.questions[1].refs = [];
    expect(errorsOf(d)).toEqual(expect.arrayContaining([expect.stringContaining("iki kez"), expect.stringContaining("en az bir referans")]));
  });
  it("geçersiz anahtar ve konuyu reddeder", () => {
    const d = clone();
    d.questions[0].key = "sms 1";
    d.questions[0].topic = "sms";
    expect(errorsOf(d)).toHaveLength(2);
  });
  it("kütüphanede olmayan referansları listeler", () => {
    const known = new Set([refKey({ authority: "SHGM", regulation: "SHT-SMS", ref: "Madde 7" })]);
    expect(missingRefs(valid as BankFile, known)).toEqual(["SMS-01: EASA EAR-ORO ORO.GEN.200(a)(2)", "ERP-01: SHGM SHT-SMS Ek-5(4)"]);
  });
});

// Depodaki bankalar geçerli olmalı ve her referans mevzuat verisinde bulunmalı.
function regulationFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((n) => {
    const p = path.join(dir, n);
    if (statSync(p).isDirectory()) return regulationFiles(p);
    return /\.(ai-check|second-check|applicability)\.json$/.test(n) || !n.endsWith(".json") ? [] : [p];
  });
}

describe("regulations/checklists", () => {
  const root = path.resolve(__dirname, "../../../regulations");
  const known = new Set<string>();
  for (const f of regulationFiles(path.join(root, "data"))) {
    const d = JSON.parse(readFileSync(f, "utf8"));
    if (!d.authority || !d.regulation || !Array.isArray(d.requirements)) continue;
    for (const r of d.requirements) known.add(refKey({ authority: d.authority.code, regulation: d.regulation.code, ref: r.ref }));
  }
  const banks = readdirSync(path.join(root, "checklists")).filter((n) => n.endsWith(".json"));
  it.each(banks)("%s geçerli ve tüm referansları kütüphanede", (name) => {
    const raw = JSON.parse(readFileSync(path.join(root, "checklists", name), "utf8"));
    const r = validateBankFile(raw);
    expect(r.ok ? [] : r.errors).toEqual([]);
    if (r.ok) expect(missingRefs(r.value, known)).toEqual([]);
  });
});
