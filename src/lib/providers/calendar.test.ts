import { describe, expect, it } from "vitest";
import { isMonth, monthTitle, monthWeeks, shiftMonth } from "./calendar";

describe("takvim ayı", () => {
  it("haftayı pazartesiyle başlatır ve ay dışını boş bırakır", () => {
    const weeks = monthWeeks("2026-12"); // 1 Aralık 2026 salı
    expect(weeks).toHaveLength(5);
    expect(weeks[0]).toEqual([null, "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"]);
    expect(weeks[4]).toEqual(["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", null, null, null]);
  });
  it("dört ve altı haftalık ayları ve artık yılı doğru böler", () => {
    expect(monthWeeks("2027-02")).toHaveLength(4); // 1 Şubat 2027 pazartesi
    expect(monthWeeks("2027-05")).toHaveLength(6); // 1 Mayıs 2027 cumartesi
    expect(monthWeeks("2028-02").flat().filter(Boolean)).toHaveLength(29);
  });
  it("yıl sınırında ay değiştirir", () => {
    expect(shiftMonth("2026-12", 1)).toBe("2027-01");
    expect(shiftMonth("2027-01", -1)).toBe("2026-12");
    expect(shiftMonth("2026-12", 0)).toBe("2026-12");
  });
  it("ay adını Türkçe yazar, geçersiz ayı reddeder", () => {
    expect(monthTitle("2026-08")).toBe("Ağustos 2026");
    expect(["2026-13", "2026-1", "1999-01", undefined, ["2026-01"]].some(isMonth)).toBe(false);
  });
});
