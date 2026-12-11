import { describe, expect, it } from "vitest";
import { normalizeBody, planRequirements, removedRefs, validateRegulationFile } from "./file";

const valid = {
  authority: { code: "SHGM", name: "Sivil Havacılık Genel Müdürlüğü" },
  regulation: { code: "SHT-SMS", title: "Emniyet Yönetim Sistemi Talimatı", kind: "talimat", phase: "faz_1a" },
  revision: {
    label: "Rev.0",
    published_on: "2016-11-16",
    effective_on: "2016-11-16",
    source_path: "/A000_Aeroglobe/10_Mevzuat/10.2_Talimatlar/SHT-SMS.pdf",
  },
  requirements: [
    { ref: "Madde 1", heading: "Amaç", body: "Bu talimatın amacı..." },
    { ref: "Madde 5", heading: "Emniyet politikası", body: "İşletme bir emniyet politikası oluşturur." },
    { ref: "Madde 5(1)", body: "Politika sorumlu müdür tarafından imzalanır.", parent_ref: "Madde 5" },
  ],
};

function clone() {
  return JSON.parse(JSON.stringify(valid));
}

describe("validateRegulationFile", () => {
  it("geçerli dosyayı kabul eder", () => {
    const r = validateRegulationFile(valid);
    expect(r.ok).toBe(true);
  });

  it("nesne olmayan girdiyi reddeder", () => {
    expect(validateRegulationFile([])).toEqual({ ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] });
  });

  it("geçersiz tarih ve tür değerlerini bildirir", () => {
    const f = clone();
    f.revision.effective_on = "2026-02-30";
    f.regulation.kind = "kanun";
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.errors).toContain("revision.effective_on YYYY-AA-GG biçiminde geçerli bir tarih olmalı");
      expect(r.errors.some((e) => e.startsWith("regulation.kind"))).toBe(true);
    }
  });

  it("kaynak yolu 10_Mevzuat dışında olamaz", () => {
    const f = clone();
    f.revision.source_path = "/Downloads/SHT-SMS.pdf";
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("revision.source_path /A000_Aeroglobe/10_Mevzuat/ ile başlamalı");
  });

  it("kaynak yolunda '..' yol bölümünü reddeder", () => {
    const f = clone();
    f.revision.source_path = "/A000_Aeroglobe/10_Mevzuat/../../x.pdf";
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toEqual(["revision.source_path '..' yol bölümü içeremez"]);
  });

  it("başında veya sonunda boşluk olan ref'i reddeder", () => {
    const f = clone();
    f.requirements.push({ ref: " Madde 7", body: "x" });
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("requirements[3]: ref başında veya sonunda boşluk olamaz");
  });

  it("başında veya sonunda boşluk olan parent_ref'i reddeder", () => {
    const f = clone();
    f.requirements.push({ ref: "Madde 6", body: "x", parent_ref: "Madde 5 " });
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("requirements[3]: parent_ref başında veya sonunda boşluk olamaz");
  });

  it("tekrar eden referansı ve ileriye dönük üst maddeyi bildirir", () => {
    const f = clone();
    f.requirements.push({ ref: "Madde 1", body: "tekrar" });
    f.requirements.unshift({ ref: "Madde 0(1)", body: "x", parent_ref: "Madde 0" });
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.errors).toContain("requirements[4]: 'Madde 1' tekrar ediyor");
      expect(r.errors).toContain("requirements[0]: parent_ref 'Madde 0' daha önce tanımlanmış bir madde olmalı");
    }
  });

  it("boş madde listesini ve boş metni reddeder", () => {
    const f = clone();
    f.requirements = [];
    expect(validateRegulationFile(f).ok).toBe(false);
    const g = clone();
    g.requirements[0].body = "   ";
    const r = validateRegulationFile(g);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("requirements[0]: ref ve body zorunlu");
  });
});

describe("planRequirements", () => {
  const previous = [
    { id: "p1", ref: "Madde 1", body: "Bu talimatın  amacı...\n" },
    { id: "p2", ref: "Madde 5", body: "Eski politika metni." },
    { id: "p3", ref: "Madde 9", body: "Kaldırılan madde." },
  ];

  it("ilk revizyonda her madde yenidir", () => {
    expect(planRequirements([], valid.requirements).map((r) => r.change)).toEqual(["new", "new", "new"]);
  });

  it("aynı, değişmiş ve yeni maddeleri ayırır; boşluk farkı değişiklik sayılmaz", () => {
    const plan = planRequirements(previous, valid.requirements);
    expect(plan.map((r) => [r.ref, r.change, r.predecessor_id])).toEqual([
      ["Madde 1", "unchanged", "p1"],
      ["Madde 5", "modified", "p2"],
      ["Madde 5(1)", "new", null],
    ]);
  });

  it("kaldırılan maddeleri listeler", () => {
    expect(removedRefs(previous, valid.requirements)).toEqual(["Madde 9"]);
  });

  it("metni normalize eder", () => {
    expect(normalizeBody("  a\n\tb   c ")).toBe("a b c");
  });
});
