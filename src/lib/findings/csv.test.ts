import { describe, expect, it } from "vitest";
import { findingsCsv } from "./csv";
import type { FindingRow } from "./query";

const base: FindingRow = {
  id: "1", number: "BLG-2026-001", title: "OFP; imza \"eksik\"", description: "=HYPERLINK(\"x\")", level: "seviye_1", status: "acik",
  due_status: "overdue", due_date: "2026-12-27", original_due_date: "2026-12-27", notified_at: "2026-12-17T22:30:00+00:00", closed_at: null,
  source: "denetim", area_code: "OPS", owner_name: "Ali", regulation_code: "SHT-OPS", requirement_ref: "Madde 9", repeat_of_number: null,
  extended: false, audit_number: "DNT-2026-001",
};

describe("findingsCsv", () => {
  const csv = findingsCsv([base]);
  const [header, line] = csv.replace("\uFEFF", "").trim().split("\r\n");
  it("BOM ve noktalı virgül ayırıcı kullanır", () => {
    expect(csv.startsWith("\uFEFF")).toBe(true);
    expect(header.split(";")[0]).toBe("No");
  });
  it("ayırıcı ve tırnak içeren metni kaçırır", () => expect(line).toContain('"OFP; imza ""eksik"""'));
  it("formül enjeksiyonunu engeller", () => expect(line).toContain("'=HYPERLINK"));
  it("tarihleri gg.aa.yyyy yazar ve etiketleri Türkçe verir", () => {
    expect(line).toContain("27.12.2026");
    expect(line).toContain("Seviye 1");
    expect(line).toContain("Gecikmiş");
  });
  it("tebliğ zamanını İstanbul gününe göre yazar", () => expect(line).toContain(";18.12.2026;"));
});
