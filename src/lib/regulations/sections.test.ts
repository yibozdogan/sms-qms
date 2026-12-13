import { describe, expect, it } from "vitest";
import { MAIN_TEXT_SECTION, pendingSections, sectionOf } from "./sections";

describe("sectionOf", () => {
  it.each([
    ["Madde 12", MAIN_TEXT_SECTION],
    ["Madde 12(3)", MAIN_TEXT_SECTION],
    ["Ek Madde 1", MAIN_TEXT_SECTION],
    ["Geçici Madde 2", MAIN_TEXT_SECTION],
    ["Ek-1(a)(4)", "Ek-1"],
    ["Ek-2", "Ek-2"],
    ["ORO.GEN.200(a)", "ORO.GEN"],
    ["CAT.POL.A.105", "CAT.POL"],
    ["SPA.LVO.100", "SPA.LVO"],
    ["CAT.GEN.MPA.105(a)", "CAT.GEN"],
    ["SPA.SET-IMC.100", "SPA.SET-IMC"],
    ["SPA.PINS-VFR.100(a)", "SPA.PINS-VFR"],
    ["Tanımlar(1)", "Tanımlar"],
    ["Giriş", "Giriş"],
    ["Article 4", MAIN_TEXT_SECTION],
    ["Article 4(1)", MAIN_TEXT_SECTION],
    ["TCO.200", "TCO"],
    ["TCO.200(a)", "TCO"],
    ["AMC1 TCO.200(b)", "AMC/GM TCO"],
    ["GM1 TCO.100", "AMC/GM TCO"],
    ["GM1 TCO.300(e)(1)", "AMC/GM TCO"],
    ["AMC1 ORO.GEN.200", "AMC/GM ORO.GEN"],
    ["GM2 CAT.POL.A.105(a)", "AMC/GM CAT.POL"],
    ["FCL.001", "FCL A"],
    ["FCL.070", "FCL A"],
    ["FCL.700(a)", "FCL H"],
    ["FCL.720.A(b)", "FCL H"],
    ["FCL.740.As", "FCL H"],
    ["FCL.905.TRI(a)", "FCL J"],
    ["FCL.1000", "FCL K"],
    ["FCL.1010.SFE", "FCL K"],
    ["MED.A.020", "MED.A"],
    ["MED.A.020(a)", "MED.A"],
    ["Ek", "Ek"],
    ["§ 129.7", "§ 129.7"],
    ["§ 129.7(a)", "§ 129.7"],
    ["Appendix A to Part 212", "Appendix A to Part 212"],
  ])("%s -> %s", (ref, key) => {
    expect(sectionOf(ref)).toBe(key);
  });

  it("aynı bölümdeki paragraf ve alt maddeler aynı anahtarı verir", () => {
    expect(sectionOf("ORO.GEN.200")).toBe(sectionOf("ORO.GEN.200(a)(1)"));
  });
});

describe("pendingSections", () => {
  const rows = [
    { id: "1", ref: "Madde 1", applicability: "undetermined", applicability_suggestion: "applicable" },
    { id: "2", ref: "Madde 2", applicability: "undetermined", applicability_suggestion: "not_applicable" },
    { id: "3", ref: "ORO.GEN.100", applicability: "undetermined", applicability_suggestion: "applicable" },
    { id: "4", ref: "ORO.GEN.105", applicability: "applicable", applicability_suggestion: "applicable" },
    { id: "5", ref: "Ek-1(a)", applicability: "undetermined", applicability_suggestion: null },
  ];

  it("yalnız karar bekleyen ve önerili satırları bölümlere sayar", () => {
    expect(pendingSections(rows)).toEqual([
      { key: MAIN_TEXT_SECTION, ids: ["1", "2"], applicable: 1, notApplicable: 1 },
      { key: "ORO.GEN", ids: ["3"], applicable: 1, notApplicable: 0 },
    ]);
  });
});
