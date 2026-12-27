import { describe, expect, it } from "vitest";
import type { AuditRow } from "./audits";
import type { RegisterRow, Suggestion } from "./labels";
import { deadlines, pendingDecisions, upcoming, yearRows } from "./overview";

const row = (o: Partial<RegisterRow>): RegisterRow => ({
  id: "h1", provider_id: "p1", name: "Firma", station: null, status: "onayli", blocks: [], approvals: [], last_event_id: "e1", awaits_operation_decision: false,
  status_note: null, next_evaluation_on: null, contract_ends_on: null, follow_up_on: null, ...o,
} as RegisterRow);
const audit = (o: Partial<AuditRow>) => ({ id: "a1", number: "REP-1", title: "Firma", provider_service_id: "h1", purpose: "periyodik", status: "planlandi", planned_date: "2027-02-01", ...o } as AuditRow);
const approval = (o: object) => ({ id: "o1", name: "Ruhsat", authority: "SHGM", number: "1", scope: null, valid_until: null, required: true, ...o });
const item = (source_table: string, source_id: string, due_date = "2027-01-10") => ({ source_table, source_id, due_date });

describe("pendingDecisions", () => {
  const suggestion: Suggestion = {
    service_id: "h1", question: "Askıya alınsın mı?", target: "askida", urgent: true, rejectable: true, audit_id: null,
    reasons: [{ key: "seviye_1:x", target: "askida", reason: "NCR-1 Seviye 1 bulgu açık", article: "P-QM-013 5.9(5)" }],
  };
  it("dört karar türünü sorusu ve sayfasıyla verir, yakın olan önce", () => {
    const rows = [row({ awaits_operation_decision: true, status_note: "Askıya alındı", blocks: ["onay_suresi:o1"], approvals: [approval({ valid_until: "2027-01-01" })] })];
    const got = pendingDecisions(
      [item("provider_suggestions", "h1", "2027-01-12"), item("provider_status_events", "e1"), item("provider_approvals", "o1", "2027-01-11"), item("provider_audits", "a1", "2027-01-09")],
      rows, [suggestion], [audit({})]);
    expect(got.map((d) => [d.question, d.href])).toEqual([
      ["Denetim raporu onaylansın mı?", "/denetim/a1"],
      ["Operasyon nasıl sürsün?", "/saglayicilar/firmalar/p1?hizmet=h1"],
      ["Onay hâlâ geçerli mi?", "/saglayicilar/firmalar/p1?hizmet=h1"],
      ["Askıya alınsın mı?", "/saglayicilar/firmalar/p1?hizmet=h1#karar"],
    ]);
    expect(got[3].reasons).toEqual(["NCR-1 Seviye 1 bulgu açık"]);
  });
  it("karar istemeyen işleri göstermez", () => {
    // İleri tarihli takip hatırlatması, süresi dolmamış veya teyit edilmiş onay, yazılacak rapor, denetim planlama.
    expect(pendingDecisions([item("provider_status_events", "e1"), item("provider_approvals", "o1"), item("provider_audits", "a1"), item("provider_audit_due", "h1"), item("provider_suggestions", "yok")],
      [row({ approvals: [approval({ valid_until: "2027-02-01" })] })], [suggestion], [])).toEqual([]);
  });
});

describe("deadlines", () => {
  it("beş tarih türünü verir; zorunlu olmayan onayı, adayı ve tarihsiz bulguyu vermez", () => {
    const rows = [
      row({ next_evaluation_on: "2027-03-01", contract_ends_on: "2027-01-20", follow_up_on: "2027-01-05", approvals: [approval({ valid_until: "2027-04-10" }), approval({ id: "o2", valid_until: "2027-01-15", required: false })] }),
      row({ id: "h2", status: null, contract_ends_on: "2027-02-02" }),
    ];
    const finding = { id: "b1", number: "NCR-1", provider_service_id: "h1", provider_name: "Firma", due_date: "2027-01-02" };
    expect(deadlines(rows, [finding, { ...finding, id: "b2", due_date: null }]).map((d) => [d.kind, d.day, d.service_id])).toEqual([
      ["denetim", "2027-03-01", "h1"], ["onay", "2027-04-10", "h1"], ["sozlesme", "2027-01-20", "h1"], ["takip", "2027-01-05", "h1"], ["bulgu", "2027-01-02", "h1"],
    ]);
  });
});

describe("upcoming", () => {
  it("önce gecikenleri, sonra ay ay 90 günü verir", () => {
    const rows = [row({ next_evaluation_on: "2027-03-01", contract_ends_on: "2027-01-20", follow_up_on: "2027-01-05", approvals: [approval({ valid_until: "2027-04-10" }), approval({ id: "o2", valid_until: "2027-01-15", required: false })] })];
    const got = upcoming(rows, [], [{ id: "b1", number: "NCR-1", provider_service_id: "h1", provider_name: "Firma", due_date: "2027-01-02" }], "2027-01-10");
    expect(got.map((g) => [g.title, g.late, g.items.map((i) => i.day)])).toEqual([
      ["Gecikenler", true, ["2027-01-02", "2027-01-05"]],
      ["Ocak 2027", false, ["2027-01-20"]],
      ["Mart 2027", false, ["2027-03-01"]],
      ["Nisan 2027", false, ["2027-04-10"]],
    ]);
  });
  it("91. gün listede yoktur; bugün gecikmiş sayılmaz", () => {
    expect(upcoming([row({ contract_ends_on: "2027-04-11" })], [], [], "2027-01-10")).toEqual([]);
    expect(upcoming([row({ contract_ends_on: "2027-01-10" })], [], [], "2027-01-10")[0].late).toBe(false);
  });
  it("denetim planlandıysa son gün yerine plan görünür; aday ve çıkarılan kayıt görünmez", () => {
    const got = upcoming([row({ next_evaluation_on: "2027-02-20" }), row({ id: "h2", status: null, contract_ends_on: "2027-02-02" }), row({ id: "h3", status: "cikarildi", contract_ends_on: "2027-02-02" })], [audit({})], [], "2027-01-10");
    expect(got.flatMap((g) => g.items.map((i) => i.what))).toEqual(["Planlı denetim: Periyodik"]);
  });
  it("raporu bekleyen denetim gecikmiş görünmez, planlanmamış da sayılmaz", () => {
    expect(upcoming([row({ next_evaluation_on: "2027-02-20" })], [audit({ status: "onay_bekliyor", planned_date: "2027-01-05" })], [], "2027-01-10")).toEqual([]);
  });
});

describe("yearRows", () => {
  it("her planlı denetim bir satırdır; son tarihler firmanın ilk denetiminde bir kez durur", () => {
    const rows = [row({ contract_ends_on: "2027-05-01" }), row({ id: "h2", name: "Denetimsiz" }), row({ id: "h3", name: "Aday", status: null })];
    const audits = [audit({ id: "a2", planned_date: "2027-09-01" }), audit({ id: "a1", planned_date: "2027-02-01" }), audit({ id: "a3", planned_date: "2026-12-01" }), audit({ id: "a4", provider_service_id: "süzülmüş" })];
    expect(yearRows(2027, rows, audits, deadlines(rows, [])).map((r) => [r.service.id, r.audit?.id ?? null, r.dates.map((d) => d.kind)])).toEqual([
      ["h1", "a1", ["sozlesme"]], ["h1", "a2", []], ["h2", null, []],
    ]);
  });
  it("önceki yıl planlanıp bu yıl yapılan denetim yapıldığı yılda görünür", () => {
    const moved = [audit({ planned_date: "2026-12-20", performed_on: "2027-01-05" })];
    expect(yearRows(2027, [row({})], moved, [])[0].audit?.id).toBe("a1");
    expect(yearRows(2026, [row({})], moved, [])[0].audit).toBeNull();
  });
});
