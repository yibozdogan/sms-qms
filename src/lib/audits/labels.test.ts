import { describe, expect, it } from "vitest";
import { latestReschedule, reportBlockers } from "./labels";

describe("latestReschedule", () => {
  it("3 ay ekler", () => expect(latestReschedule("2027-01-15")).toBe("2027-04-15"));
  it("ay sonunu taşırmaz (Postgres interval ile aynı)", () => expect(latestReschedule("2026-11-30")).toBe("2027-02-28"));
  it("yıl atlar", () => expect(latestReschedule("2026-12-31")).toBe("2027-03-31"));
});

describe("reportBlockers", () => {
  it("yanıtsız ve bulgusuz uygunsuzlukları sayar", () => {
    expect(
      reportBlockers([
        { result: null, finding_id: null },
        { result: "uygun", finding_id: null },
        { result: "uygunsuz", finding_id: null },
        { result: "gozlem", finding_id: "x" },
        { result: "uygulanmaz", finding_id: null },
      ]),
    ).toEqual({ unanswered: 1, unlinked: 1 });
  });
});
