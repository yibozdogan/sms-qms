import { describe, expect, it } from "vitest";
import { applyCmFilter, indexCmStatus, parseCmFilter, type CmStatus } from "./cm-status";

const row = (code: string, ref: string, checked: number, open: number): CmStatus => ({
  regulation_code: code, ref, checked_count: checked, last_checked_on: checked ? "2026-12-17" : null,
  nonconform_count: 0, finding_count: open, open_finding_count: open, overdue_finding_count: 0,
});
const items = [{ belge: "SHT-A", ref: "Madde 1" }, { belge: "SHT-A", ref: "Madde 2" }, { belge: "SHT-B", ref: "Madde 1" }];
const index = indexCmStatus([row("SHT-A", "Madde 1", 2, 1), row("SHT-B", "Madde 1", 0, 1)]);

describe("applyCmFilter", () => {
  it("süzgeç yoksa hepsi", () => expect(applyCmFilter(items, index, null)).toHaveLength(3));
  it("açık bulgusu olanlar", () => expect(applyCmFilter(items, index, "acik_bulgu").map((i) => i.belge + i.ref)).toEqual(["SHT-AMadde 1", "SHT-BMadde 1"]));
  it("denetlenenler", () => expect(applyCmFilter(items, index, "denetlendi")).toEqual([items[0]]));
  it("denetlenmeyenler (kaydı olmayan dahil)", () => expect(applyCmFilter(items, index, "denetlenmedi")).toEqual([items[1], items[2]]));
});

describe("parseCmFilter", () => {
  it("geçersizi yok sayar", () => expect(parseCmFilter("x")).toBeNull());
  it("geçerliyi alır", () => expect(parseCmFilter(["acik_bulgu"])).toBe("acik_bulgu"));
});

describe("indexCmStatus", () => {
  it("PostgREST'in metin döndürdüğü sayıları sayıya çevirir", () => {
    const idx = indexCmStatus([{ ...row("X", "1", 0, 0), open_finding_count: "3" as unknown as number }]);
    expect(idx.get("X\u00001")?.open_finding_count).toBe(3);
  });
});
