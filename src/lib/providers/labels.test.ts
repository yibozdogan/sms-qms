import { describe, expect, it } from "vitest";
import { blockText, decisionOptions, listState, missingHolidayYears, type Approval } from "./labels";

const approval: Approval = { id: "a1", name: "Part-145", authority: "EASA", number: "1", scope: null, valid_until: "2027-03-01", required: true };
const base = { listed: false, status: "kosullu" as const, status_note: "Not", blocks: [] as string[], waived_blocks: [] as string[], approvals: [approval], temporary_measure: false };

describe("blockText", () => {
  it("hizmeti durduran olayın türünü koddan okur", () => {
    expect(blockText("erisim_reddi:x1", [approval])).toBe("Denetime veya SHGM erişimine izin verilmedi");
    expect(blockText("onay_gecersiz:a1", [approval])).toBe("Part-145 (EASA) geçersiz");
  });
});

describe("listState", () => {
  it("üç durumu nedeniyle verir", () => {
    expect(listState({ ...base, listed: true })).toEqual({ label: "Onaylı listede", reason: null });
    expect(listState({ ...base, listed: true, temporary_measure: true }).reason).toBe("Geçici önlemle");
    expect(listState({ ...base, status: null, status_note: null })).toEqual({ label: "Aday", reason: "İlk değerlendirme bekleniyor" });
    expect(listState({ ...base, status: "askida" })).toEqual({ label: "Hizmet alınmaz", reason: "Not" });
  });
  it("kaldırılmamış nedenlerin tümünü yazar", () => {
    const r = listState({ ...base, blocks: ["onay_suresi:a1", "sozlesme_onayi"], waived_blocks: ["onay_suresi:a1"] });
    expect(r.reason).toBe("Sözleşme SHGM onayında");
  });
});

describe("blockText", () => {
  it("onayı adıyla ve tarihiyle gösterir", () => {
    expect(blockText("onay_suresi:a1", [approval])).toBe("Part-145 (EASA) süresi 01.03.2027 tarihinde doldu, güncel belge bekleniyor");
    expect(blockText("onay_gecersiz:a1", [approval])).toBe("Part-145 (EASA) geçersiz");
  });
});

describe("decisionOptions", () => {
  const values = (status: Parameters<typeof decisionOptions>[0]["status"], tier = 1, approval_state: "otorite_onayli" | "onaysiz" = "otorite_onayli", blocks: string[] = []) =>
    decisionOptions({ status, tier, approval_state, blocks }).map((o) => o.value);
  it("statüye göre kararları sınırlar", () => {
    expect(values(null)).toEqual(["kosullu", "aday"]);
    expect(values(null, 1, "onaysiz")).toEqual(["onayli", "aday"]);
    expect(values(null, 3)).toEqual(["kullanilmaz"]);
    expect(values("askida")).toEqual(["kosullu", "askida", "cikarildi"]);
    expect(values("cikarildi")).toEqual([]);
  });
  it("Seviye 1 açıkken hizmeti sürdüren kararları göstermez", () => {
    expect(values("onayli", 1, "otorite_onayli", ["seviye_1:NCR-2027-01"])).toEqual(["askida", "cikarildi"]);
    expect(values("askida", 1, "otorite_onayli", ["seviye_1:NCR-2027-01"])).toEqual(["askida", "cikarildi"]);
    expect(values(null, 1, "otorite_onayli", ["seviye_1:NCR-2027-01"])).toEqual(["aday"]);
  });
  it("hizmeti durduran kararlarda operasyona etkiyi, koşullu devamda takip tarihini sorar", () => {
    const o = decisionOptions({ status: "onayli", tier: 1, approval_state: "otorite_onayli", blocks: [] });
    expect(o.filter((x) => x.impact).map((x) => x.value)).toEqual(["askida", "cikarildi"]);
    expect(o.filter((x) => x.followUp).map((x) => x.value)).toEqual(["kosullu"]);
  });
});

describe("missingHolidayYears", () => {
  it("dini bayramı girilmemiş yılı, ekimden sonra gelecek yılı da bildirir", () => {
    expect(missingHolidayYears([{ day: "2027-03-10", religious: true }], "2027-05-01")).toEqual([]);
    expect(missingHolidayYears([{ day: "2027-03-10", religious: true }, { day: "2028-01-01", religious: false }], "2027-10-01")).toEqual([2028]);
  });
});
