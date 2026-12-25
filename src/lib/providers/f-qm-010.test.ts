import { describe, expect, it } from "vitest";
import { F_QM_010_COLUMNS, fqm010Csv, fqm010Rows } from "./f-qm-010";
import type { RegisterRow } from "./labels";

const row: RegisterRow = {
  id: "s1", provider_id: "p1", name: "Örnek Bakım", country: "Türkiye", city: "İstanbul", station: null, service_type: "bakim", scope: "Hat bakımı",
  area_code: "HS-MRO", manager_id: "u1", manager_name: "A B", approval_state: "otorite_onayli", tier: 1, status: "askida", status_on: "2027-02-01",
  last_event_id: null, temporary_measure: false, waived_blocks: [], contract_no: "S-1", contract_date: null, internal_approval_no: "İO-2",
  contract_ends_on: "2028-01-31", contract_needs_authority: true, contract_authority_approved_on: null, service_started_on: "2027-01-10", note: null,
  blocks: ["sozlesme_onayi"], listed: false, status_note: "=Seviye 1", status_article: null, follow_up_on: null, decided_as: "direktor",
  awaits_operation_decision: false, last_evaluated_on: "2027-01-05", last_evaluation_method: "uzaktan", last_report_no: "REP-QM-2027-01",
  next_evaluation_on: "2028-01-05", report_relied_on: null,
  open_findings: ["NCR-2027-03", "NCR-2027-05"], next_audit_id: null, next_audit_number: null, next_audit_on: null, interval_extended: false,
  approvals: [{ id: "a1", name: "Part-145", authority: "EASA", number: "145.1", scope: null, valid_until: null, required: true }],
};
const col = (r: string[], name: (typeof F_QM_010_COLUMNS)[number]) => r[F_QM_010_COLUMNS.indexOf(name)];

describe("F-QM-010", () => {
  it("26 sütunu formdaki sırayla doldurur", () => {
    const [r] = fqm010Rows([row]);
    expect(F_QM_010_COLUMNS).toHaveLength(26);
    expect(r).toHaveLength(26);
    expect(col(r, "Statü")).toBe("Askıda");
    expect(col(r, "Sözleşme / İç Onay")).toBe("S-1 / İO-2");
    expect(col(r, "Son Değerlendirme Yöntemi")).toBe("Uzaktan");
    expect(col(r, "Açık Bulgular (NCR No)")).toBe("NCR-2027-03, NCR-2027-05");
  });
  it("süresiz onayda tarihi boş bırakır ve Açıklama'ya yazar", () => {
    const [r] = fqm010Rows([row]);
    expect(col(r, "Onay Geçerlilik Tarihi")).toBe("");
    expect(col(r, "Açıklama")).toBe("süresiz; Sözleşme SHGM onayında");
  });
  it("adayı almaz, sırayı boşluksuz verir", () => {
    const rows = fqm010Rows([{ ...row, status: null }, row, { ...row, status: "onayli" }]);
    expect(rows.map((r) => r[0])).toEqual(["1", "2"]);
    expect(col(rows[1], "Statü Gerekçesi")).toBe("");
  });
  it("CSV'de formül enjeksiyonunu engeller", () => {
    expect(fqm010Csv([row])).toContain(";'=Seviye 1;");
  });
});
