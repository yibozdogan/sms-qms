import { describe, expect, it } from "vitest";
import { planDecisions, decisionsByDocument, type BaselineDecision, type DbRequirement } from "./decisions";

const row = (over: Partial<DbRequirement>): DbRequirement => ({
  id: "1", ref: "A", applicability: "undetermined", applicability_suggestion: "applicable",
  applicability_suggestion_note: "not", verification: "verified", ...over,
});
const dec = (ref: string, karar: BaselineDecision["karar"], not = "not"): [string, BaselineDecision] => [ref, { belge: "X", ref, karar, not }];

describe("baseline kararlarının planı", () => {
  it("öneriyle aynı kararı toplu onaya, farklıyı tek tek kayda, çelişkiyi bekleyene ayırır", () => {
    const plan = planDecisions(
      [
        row({ id: "1", ref: "A" }),
        row({ id: "2", ref: "B" }),
        row({ id: "3", ref: "C", applicability_suggestion: null, applicability_suggestion_note: null }),
        row({ id: "4", ref: "D" }),
      ],
      new Map([dec("A", "applicable"), dec("B", "not_applicable", "uygulanmaz"), dec("C", "applicable", ""), dec("D", null)]),
    );
    expect(plan.acceptIds).toEqual(["1"]);
    expect(plan.overrides).toEqual([
      { id: "2", applicability: "not_applicable", note: "uygulanmaz" },
      { id: "3", applicability: "applicable", note: "Baseline kararı" },
    ]);
    expect(plan.conflicts).toEqual([{ id: "4", ref: "D" }]);
  });

  it("verilmiş kararlara, reddedilmiş ve baseline dışı maddelere dokunmaz", () => {
    const plan = planDecisions(
      [row({ ref: "A", applicability: "applicable" }), row({ ref: "B", verification: "rejected" }), row({ ref: "Z" })],
      new Map([dec("A", "not_applicable"), dec("B", "applicable")]),
    );
    expect(plan).toEqual({ acceptIds: [], overrides: [], conflicts: [], skipped: 3 });
  });

  it("belgeye göre gruplar", () => {
    const m = decisionsByDocument({ baseline: "x", items: [{ belge: "S", ref: "1", karar: null, not: "" }] });
    expect(m.get("S")?.get("1")?.karar).toBeNull();
  });
});
