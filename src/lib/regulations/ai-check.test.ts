import { describe, expect, it } from "vitest";
import { contentHash, selectSample, validateAiCheckFile } from "./ai-check";

const refs = ["Madde 1", "Madde 2", "Madde 2(1)", "Madde 3"];
const valid = {
  authority_code: "SHGM",
  regulation_code: "SHT-ORNEK",
  revision_label: "Rev.0",
  checker: "doğrulama ajanı",
  content_sha256: "a".repeat(64),
  missing_refs: [],
  results: [
    { ref: "Madde 1", result: "match" },
    { ref: "Madde 2", result: "match" },
    { ref: "Madde 2(1)", result: "match" },
    { ref: "Madde 3", result: "mismatch", note: "Kaynakta on yıl yazıyor" },
  ],
};

function clone() {
  return JSON.parse(JSON.stringify(valid));
}

describe("contentHash", () => {
  const items = [
    { ref: "Madde 2", body: "İki" },
    { ref: "Madde 1", body: "Bir" },
  ];

  it("64 karakterlik küçük harf onaltılık döner", () => {
    expect(contentHash(items)).toMatch(/^[0-9a-f]{64}$/);
  });

  it("sıradan bağımsızdır", () => {
    expect(contentHash(items)).toBe(contentHash([...items].reverse()));
  });

  it("boşluk farklarını yok sayar", () => {
    expect(contentHash(items)).toBe(contentHash([{ ref: "Madde 2", body: "  İki \n" }, { ref: "Madde 1", body: "Bir" }]));
  });

  it("metin veya ref değişince farklılaşır", () => {
    expect(contentHash(items)).not.toBe(contentHash([{ ref: "Madde 2", body: "İki." }, { ref: "Madde 1", body: "Bir" }]));
    expect(contentHash(items)).not.toBe(contentHash([{ ref: "Madde 3", body: "İki" }, { ref: "Madde 1", body: "Bir" }]));
  });
});

describe("validateAiCheckFile", () => {
  it("geçerli dosyayı kabul eder", () => {
    expect(validateAiCheckFile(valid, refs).ok).toBe(true);
  });

  it("uyumsuz sonuç gerekçe ister", () => {
    const f = clone();
    delete f.results[3].note;
    const r = validateAiCheckFile(f, refs);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("results[3]: uyumsuz sonuç için note zorunlu");
  });

  it("content_sha256 eksik veya bozuksa reddeder", () => {
    for (const bad of [undefined, "", "abc", "A".repeat(64), "g".repeat(64), 5]) {
      const f = clone();
      if (bad === undefined) delete f.content_sha256;
      else f.content_sha256 = bad;
      const r = validateAiCheckFile(f, refs);
      expect(r.ok).toBe(false);
      if (!r.ok) expect(r.errors.some((e) => e.startsWith("content_sha256"))).toBe(true);
    }
  });

  it("eksik, fazla ve tekrar eden maddeleri bildirir", () => {
    const f = clone();
    f.results[0].ref = "Madde 9";
    f.results.push({ ref: "Madde 2", result: "match" });
    const r = validateAiCheckFile(f, refs);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.errors).toContain("results[0]: 'Madde 9' bu revizyonda yok");
      expect(r.errors).toContain("results[4]: 'Madde 2' tekrar ediyor");
      expect(r.errors).toContain("'Madde 1' için sonuç yok");
    }
  });

  it("zorunlu alanları ve missing_refs listesini denetler", () => {
    const f = clone();
    f.checker = "";
    f.missing_refs = "Madde 4";
    const r = validateAiCheckFile(f, refs);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.errors).toContain("authority_code, regulation_code, revision_label ve checker zorunlu");
      expect(r.errors).toContain("missing_refs metin listesi olmalı");
    }
  });
});

describe("selectSample", () => {
  const many = Array.from({ length: 100 }, (_, i) => `Madde ${i + 1}`);

  it("%10 seçer, en az 3, en fazla küme boyutu", () => {
    expect(selectSample(many, "rev")).toHaveLength(10);
    expect(selectSample(many.slice(0, 5), "rev")).toHaveLength(3);
    expect(selectSample(many.slice(0, 2), "rev")).toHaveLength(2);
    expect(selectSample([], "rev")).toEqual([]);
  });

  it("aynı tohumla aynı seçimi yapar, girdi sırasından etkilenmez", () => {
    const a = selectSample(many, "rev-1");
    const b = selectSample([...many].reverse(), "rev-1");
    expect(b).toEqual(a);
  });

  it("farklı tohum farklı seçim üretir", () => {
    expect(selectSample(many, "rev-1")).not.toEqual(selectSample(many, "rev-2"));
  });

  it("girdideki tekrar eden referansları tekilleştirir", () => {
    const dup = [...many, ...many];
    const s = selectSample(dup, "rev");
    expect(s).toHaveLength(10);
    expect(new Set(s).size).toBe(s.length);
    const small = selectSample(["Madde 1", "Madde 1", "Madde 2", "Madde 2"], "rev");
    expect(small.sort()).toEqual(["Madde 1", "Madde 2"]);
  });

  it("eşit karma değerinde sıralamayı kod birimi karşılaştırmasıyla yapar", () => {
    // "rev" tohumunda aynı karma değerine sahip iki madde; localeCompare ve < farklı sonuç verir.
    expect(selectSample(["Madde aLNFwl", "Madde Qgpene"], "rev")).toEqual(["Madde Qgpene", "Madde aLNFwl"]);
  });

  it("yalnızca verilen maddelerden seçer", () => {
    for (const ref of selectSample(many, "x")) expect(many).toContain(ref);
  });
});
