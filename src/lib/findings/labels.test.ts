import { describe, expect, it } from "vitest";
import { countOpenByDue, extensionBlocker, parseFindingFilters, type ExtensionState } from "./labels";

describe("parseFindingFilters", () => {
  it("varsayılan olarak kapanmamış bulguları gösterir", () => {
    expect(parseFindingFilters({})).toEqual({ durum: "acik_tumu", seviye: null, vade: null, saha: null, kaynak: null, mevzuat: null, madde: null });
  });
  it("'tumu' ile kapananlar dahil hepsini gösterir", () => {
    expect(parseFindingFilters({ durum: "tumu" }).durum).toBeNull();
  });
  it("geçersiz değerleri yok sayar", () => {
    expect(parseFindingFilters({ durum: "x", seviye: "seviye_9", vade: "dun", saha: "ops'; drop" })).toEqual({
      durum: "acik_tumu", seviye: null, vade: null, saha: null, kaynak: null, mevzuat: null, madde: null,
    });
  });
  it("geçerli değerleri alır", () => {
    expect(parseFindingFilters({ durum: "kapandi", seviye: "seviye_1", vade: "overdue", saha: "OPS" })).toEqual({
      durum: "kapandi", seviye: "seviye_1", vade: "overdue", saha: "OPS", kaynak: null, mevzuat: null, madde: null,
    });
  });
  it("kaynağa göre süzer", () => {
    expect(parseFindingFilters({ kaynak: "hizmet_saglayici" }).kaynak).toBe("hizmet_saglayici");
    expect(parseFindingFilters({ kaynak: "x" }).kaynak).toBeNull();
  });
  it("madde süzgecini yalnız mevzuatla birlikte alır", () => {
    expect(parseFindingFilters({ mevzuat: "SHT-OPS", madde: "Madde 9(4)" })).toMatchObject({ mevzuat: "SHT-OPS", madde: "Madde 9(4)" });
    expect(parseFindingFilters({ madde: "Madde 1" }).madde).toBeNull();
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

describe("extensionBlocker", () => {
  const s2: ExtensionState = {
    source: "denetim", level: "seviye_2", status: "acik", due_date: "2027-05-30", due_status: "on_track", hasPending: false, hasApproved: false,
  };
  it("süresi dolmamış Seviye 2'de ve süreli gözlemde istenebilir", () => {
    expect(extensionBlocker(s2)).toBeNull();
    expect(extensionBlocker({ ...s2, level: "gozlem", due_status: "due_today" })).toBeNull();
  });
  it("Seviye 1, ikinci talep ve dolmuş süre için nedeni söyler", () => {
    expect(extensionBlocker({ ...s2, level: "seviye_1" })).toBe("Seviye 1 bulguya ek süre verilmez.");
    expect(extensionBlocker({ ...s2, hasApproved: true })).toBe("Ek süre bir kez verilir; bu bulguda kullanıldı.");
    expect(extensionBlocker({ ...s2, due_status: "overdue" })).toBe("Süre dolduğu için ek süre istenemez.");
    expect(extensionBlocker({ ...s2, hasPending: true })).toBe("Karar bekleyen bir talep var.");
  });
  it("otorite bulgusunda denetleyen kuruluşun süresi geçerlidir", () => {
    expect(extensionBlocker({ ...s2, source: "otorite_denetimi", level: "seviye_1", hasApproved: true, due_status: "overdue" })).toBeNull();
  });
  it("kapanmış veya vadesiz bulguda istenmez", () => {
    expect(extensionBlocker({ ...s2, status: "kapandi" })).toBe("Bulgu kapandı.");
    expect(extensionBlocker({ ...s2, due_date: null, due_status: "no_due" })).toBe("Vadesiz bulguda ek süre gerekmez.");
  });
});
