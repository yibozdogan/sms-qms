import { describe, expect, it } from "vitest";
import { overdueIn, quarterOf, shiftQuarter } from "./quarter";

describe("çeyrek", () => {
  it("dönem verilmezse biten son çeyreği seçer", () => {
    expect(quarterOf(undefined, "2027-01-02")).toEqual({ key: "2026-4", label: "2026 4. çeyrek", from: "2026-10-01", to: "2026-12-31" });
    expect(quarterOf("2027-9", "2027-07-01").key).toBe("2027-2");
    expect(quarterOf("2027-1", "2027-07-01").to).toBe("2027-03-31");
    expect(quarterOf("2027-3", "2027-07-01").to).toBe("2027-09-30");
  });
  it("yıl sınırında çeyrek değiştirir", () => {
    expect(shiftQuarter(quarterOf("2027-1", "2027-07-01"), -1)).toBe("2026-4");
    expect(shiftQuarter(quarterOf("2026-4", "2027-07-01"), 1)).toBe("2027-1");
  });
});

describe("overdueIn", () => {
  const q = quarterOf("2027-1", "2027-05-01");
  const f = (id: string, due_date: string | null, closed_at: string | null = null) => ({ id, due_date, closed_at });
  it("dönemde gecikmiş olanı gecikme günüyle verir, en çok geciken önce", () => {
    const got = overdueIn([f("acik", "2027-03-21"), f("kapandi", "2027-01-10", "2027-01-15T09:00:00Z"), f("sonra", "2027-02-20", "2027-04-20T09:00:00Z")], q, "2027-05-01");
    expect(got.map((x) => [x.id, x.late, x.closed_on])).toEqual([["sonra", 39, null], ["acik", 10, null], ["kapandi", 5, "2027-01-15"]]);
  });
  it("süresinde kapananı, dönemden önce kapananı ve süresi olmayanı saymaz", () => {
    expect(overdueIn([f("vaktinde", "2027-03-01", "2027-03-01T20:00:00Z"), f("once", "2026-12-01", "2026-12-20T09:00:00Z"), f("suresiz", null), f("sonraki", "2027-04-02")], q, "2027-05-01")).toEqual([]);
  });
  it("bitmemiş çeyrekte bugüne kadar sayar", () => {
    expect(overdueIn([f("acik", "2027-04-20")], quarterOf("2027-2", "2027-05-01"), "2027-05-01")[0].late).toBe(11);
  });
});
