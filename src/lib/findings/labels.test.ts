import { describe, expect, it } from "vitest";
import { countOpenByDue, parseFindingFilters } from "./labels";

describe("parseFindingFilters", () => {
  it("varsayılan olarak kapanmamış bulguları gösterir", () => {
    expect(parseFindingFilters({})).toEqual({ durum: "acik_tumu", seviye: null, vade: null, saha: null });
  });
  it("'tumu' ile kapananlar dahil hepsini gösterir", () => {
    expect(parseFindingFilters({ durum: "tumu" }).durum).toBeNull();
  });
  it("geçersiz değerleri yok sayar", () => {
    expect(parseFindingFilters({ durum: "x", seviye: "seviye_9", vade: "dun", saha: "ops'; drop" })).toEqual({
      durum: "acik_tumu", seviye: null, vade: null, saha: null,
    });
  });
  it("geçerli değerleri alır", () => {
    expect(parseFindingFilters({ durum: "kapandi", seviye: "seviye_1", vade: "overdue", saha: "OPS" })).toEqual({
      durum: "kapandi", seviye: "seviye_1", vade: "overdue", saha: "OPS",
    });
  });
});

describe("countOpenByDue", () => {
  it("kapanmış bulguları saymaz, vade durumlarını ayrı sayar", () => {
    expect(
      countOpenByDue([
        { due_status: "overdue", status: "acik" },
        { due_status: "overdue", status: "cap_uygulaniyor" },
        { due_status: "no_due", status: "acik" },
        { due_status: "closed", status: "kapandi" },
        { due_status: "on_track", status: "dogrulama_bekliyor" },
      ]),
    ).toEqual({ overdue: 2, due_today: 0, due_soon: 0, on_track: 1, no_due: 1 });
  });
});
