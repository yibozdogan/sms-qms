import { describe, expect, it } from "vitest";
import { correctionPayload, planCorrection, type StoredRequirement } from "./correction";
import type { RequirementInput } from "./file";

const stored: StoredRequirement[] = [
  { ref: "Madde 11", heading: "MEL", body: "MEL esasları.", parent_ref: null },
  { ref: "Madde 11(1)", heading: null, body: "SHT-MMEL/MEL Talimatı ile düzenlenmiştir.", parent_ref: "Madde 11" },
  { ref: "Madde 12", heading: "Yürürlük", body: "Yayımı tarihinde yürürlüğe girer.", parent_ref: null },
];

function file(): RequirementInput[] {
  return [
    { ref: "Madde 11", heading: "MEL", body: "MEL esasları." },
    { ref: "Madde 11(1)", body: "PART-ORO da ilgili kısımda düzenlenmiştir.", parent_ref: "Madde 11" },
    { ref: "Madde 12", heading: "Yürürlük", body: "Yayımı tarihinde yürürlüğe girer." },
  ];
}

describe("planCorrection", () => {
  it("yürürlükteki revizyonda yalnız metni değişen maddeleri döndürür", () => {
    const r = planCorrection("current", stored, file());
    expect(r).toEqual({
      ok: true,
      changes: [
        {
          ref: "Madde 11(1)",
          old_heading: null,
          new_heading: null,
          old_body: "SHT-MMEL/MEL Talimatı ile düzenlenmiştir.",
          new_body: "PART-ORO da ilgili kısımda düzenlenmiştir.",
        },
      ],
    });
  });

  it("başlık değişikliğini de düzeltme sayar; dosyada olmayan başlık boş başlıktır", () => {
    const f = file();
    f[0].heading = "Asgari teçhizat listesi";
    delete f[2].heading;
    const r = planCorrection("current", stored, f);
    expect(r.ok).toBe(true);
    if (r.ok) {
      expect(r.changes.map((c) => c.ref)).toEqual(["Madde 11", "Madde 11(1)", "Madde 12"]);
      expect(r.changes[2]).toMatchObject({ old_heading: "Yürürlük", new_heading: null });
    }
  });

  it("fark yoksa boş değişiklik listesi döndürür", () => {
    const f = file();
    f[1].body = stored[1].body;
    expect(planCorrection("current", stored, f)).toEqual({ ok: true, changes: [] });
  });

  it("taslak revizyonda import:regulation --replace'e yönlendirir", () => {
    const r = planCorrection("draft", stored, file());
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toContain("--replace");
  });

  it("eski revizyonu düzeltmez", () => {
    const r = planCorrection("superseded", stored, file());
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toContain("yürürlükteki");
  });

  it("madde eklenirse reddeder", () => {
    const f = file();
    f.push({ ref: "Madde 13", body: "Yeni madde" });
    const r = planCorrection("current", stored, f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toContain("Madde 13");
  });

  it("madde silinir ya da yeniden adlandırılırsa reddeder", () => {
    const f = file();
    f[2].ref = "Madde 12/A";
    const r = planCorrection("current", stored, f);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.error).toContain("Madde 12/A");
      expect(r.error).toContain("Madde 12");
    }
  });

  it("üst madde değişirse reddeder", () => {
    const f = file();
    delete f[1].parent_ref;
    const r = planCorrection("current", stored, f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.error).toContain("Madde 11(1)");
  });
});

describe("correctionPayload", () => {
  it("tüm maddeleri veritabanı fonksiyonunun beklediği biçime çevirir", () => {
    expect(correctionPayload(file())[1]).toEqual({
      ref: "Madde 11(1)",
      heading: null,
      body: "PART-ORO da ilgili kısımda düzenlenmiştir.",
      parent_ref: "Madde 11",
    });
    expect(correctionPayload(file())[0].parent_ref).toBeNull();
  });
});
