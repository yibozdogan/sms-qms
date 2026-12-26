import { describe, expect, it } from "vitest";
import { answerSummary, auditOutcome, auditPhase, bySection, itemGap, monthIn, planPurposes, remainingText, supportsDecision } from "./audits";

describe("bySection", () => {
  it("ardışık maddeleri başlığa göre toplar, sırayı ve bölümsüz maddeyi korur", () => {
    const items = [{ n: 1, section: "A" }, { n: 2, section: "A" }, { n: 3, section: "B" }, { n: 4, section: null }];
    expect(bySection(items).map((g) => [g.title, g.items.map((i) => i.n)])).toEqual([["A", [1, 2]], ["B", [3]], [null, [4]]]);
    expect(bySection([])).toEqual([]);
  });
});

describe("auditPhase", () => {
  const a = { status: "planlandi", planned_date: "2027-06-10", original_planned_date: "2027-06-10" } as const;
  it("ileri, bugün ve geçmiş planı ayırır", () => {
    expect(auditPhase(a, "2027-06-09")).toBe("planlandi");
    expect(auditPhase(a, "2027-06-10")).toBe("suruyor");
    expect(auditPhase(a, "2027-06-11")).toBe("gecikti");
  });
  it("3 aylık süre geçmişse yeni tarihte de gecikme işareti kalır", () =>
    expect(auditPhase({ ...a, original_planned_date: "2027-01-10" }, "2027-05-01")).toBe("gecikti"));
  it("raporu bekleyen denetim sürüyor, onaylanan tamamlandı sayılır", () => {
    expect(auditPhase({ ...a, status: "onay_bekliyor" }, "2027-08-01")).toBe("suruyor");
    expect(auditPhase({ ...a, status: "raporlandi" }, "2027-08-01")).toBe("tamamlandi");
  });
});

describe("itemGap", () => {
  it("U için kanıt istemez, UY ve S için gerekçe ister", () => {
    expect(itemGap({ result: "uygun", evidence_note: null, proposed_level: null })).toBeNull();
    expect(itemGap({ result: "sorulmadi", evidence_note: " ", proposed_level: null })).toBe("Gerekçe yazın");
    expect(itemGap({ result: "uygulanmaz", evidence_note: "x", proposed_level: null })).toBeNull();
  });
  it("UD için bulgu ve seviye ister", () => {
    expect(itemGap({ result: "uygunsuz", evidence_note: null, proposed_level: "seviye_2" })).toBe("Bulguyu yazın");
    expect(itemGap({ result: "uygunsuz", evidence_note: "x", proposed_level: null })).toBe("Bulgu seviyesini seçin");
    expect(itemGap({ result: null, evidence_note: null, proposed_level: null })).toBe("Yanıt seçilmedi");
  });
});

describe("özetler", () => {
  it("S'yi uygun saymaz, kanıtsız uygunu ayrıca sayar", () =>
    expect(answerSummary([
      { result: "uygun", note: null, files: 0 }, { result: "uygun", note: "kayıt görüldü", files: 0 }, { result: "uygun", note: null, files: 1 },
      { result: "sorulmadi", note: "yetkili yok", files: 0 },
    ])).toEqual({ total: 4, uygun: 3, uygunsuz: 0, uygulanmaz: 0, sorulmadi: 1, kanitsiz: 1 }));
  it("sonuç en ağır bulgudan çıkar", () => {
    expect(auditOutcome(["gozlem", "seviye_2", "seviye_1"])).toBe("Seviye 1 bulgu var");
    expect(auditOutcome(["gozlem"])).toBe("Yalnız gözlem var");
    expect(auditOutcome([])).toBe("Bulgu yok");
  });
  it("kalan süreyi yazar", () => {
    const f = { status: "acik", due_date: "2027-05-30", awaiting_delivery: false };
    expect(remainingText(f, "2027-05-28")).toBe("2 gün kaldı");
    expect(remainingText(f, "2027-05-30")).toBe("Bugün son gün");
    expect(remainingText(f, "2027-06-02")).toBe("3 gün gecikti");
    expect(remainingText({ ...f, due_date: null, awaiting_delivery: true }, "2027-06-02")).toBe("Teslim teyidi bekleniyor");
  });
});

describe("planlama", () => {
  it("ay sırasını yalnız istenen yılda verir", () => {
    expect(monthIn(2027, "2027-12-31")).toBe(11);
    expect(monthIn(2027, "2028-01-01")).toBeNull();
  });
  it("adayda yalnız ilk değerlendirme, Kademe 3'te hiçbiri", () => {
    expect(planPurposes({ status: null, tier: 1 })).toEqual(["ilk"]);
    expect(planPurposes({ status: "askida", tier: 2 })).toEqual(["periyodik", "plansiz", "takip"]);
    expect(planPurposes({ status: null, tier: 3 })).toEqual([]);
  });
  it("yazılı denetim Onaylı kararına dayanak olmaz", () => {
    expect(supportsDecision("yazili", "onayli")).toBe(false);
    expect(supportsDecision("yazili", "kosullu")).toBe(true);
  });
});
