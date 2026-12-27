import { describe, it, expect } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import { closableByHand, resolveTargets, taskHref, type Target } from "@/lib/tasks/link";

const task = (source_table: string, kind = "action", source_id: string | null = "s1") => ({ source_table, source_id, kind });

describe("taskHref", () => {
  it.each([
    ["findings", "/bulgular/s1"],
    ["provider_findings", "/bulgular/s1"],
    ["audits", "/denetim/s1"],
    ["provider_audits", "/denetim/s1"],
    ["audit_programs", "/denetim"],
    ["regulation_revisions", "/mevzuat/s1"],
    ["provider_audit_due", "/saglayicilar/takvim?planla=s1#planla"],
    ["provider_quarter", "/saglayicilar/rapor"],
  ])("%s kimliği doğrudan sayfaya gider", (table, href) => {
    expect(taskHref(task(table))).toBe(href);
  });

  it.each<[string, Target, string]>([
    ["finding_effectiveness_checks", { findingId: "f1" }, "/bulgular/f1"],
    ["provider_overdue", { findingId: "f1" }, "/bulgular/f1"],
    ["provider_overdue", { auditId: "a1" }, "/denetim/a1"],
    ["provider_services", { providerId: "p1", serviceId: "h1" }, "/saglayicilar/firmalar/p1?hizmet=h1"],
    ["provider_approvals", { providerId: "p1", serviceId: "h1" }, "/saglayicilar/firmalar/p1?hizmet=h1"],
    ["provider_status_events", { providerId: "p1", serviceId: "h1" }, "/saglayicilar/firmalar/p1?hizmet=h1"],
    ["provider_suggestions", { providerId: "p1", serviceId: "h1" }, "/saglayicilar/firmalar/p1?hizmet=h1"],
  ])("%s çözülen kimlikle gider, çözülemezse null", (table, target, href) => {
    expect(taskHref(task(table), target)).toBe(href);
    expect(taskHref(task(table))).toBeNull();
  });

  it("üç aylık rapor işi kendi dönemini açar", () => {
    expect(taskHref(task("provider_quarter", "action", "00000000-0000-4000-8000-202600000004"))).toBe("/saglayicilar/rapor?donem=2026-4");
  });

  it("bilinmeyen tür ve boş kimlik null döner", () => {
    expect(taskHref(task("bilinmeyen"))).toBeNull();
    expect(taskHref(task("toString"))).toBeNull();
    expect(taskHref(task("findings", "cap", null))).toBeNull();
  });
});

describe("closableByHand", () => {
  it("veritabanının yasakladığı kaynaklarda ve düğmesiz türlerde false", () => {
    for (const t of ["findings", "audits", "finding_effectiveness_checks", "provider_approvals", "provider_status_events",
      "provider_findings", "provider_audits", "provider_overdue", "provider_suggestions", "provider_audit_due"]) expect(closableByHand(task(t))).toBe(false);
    for (const [t, k] of [["provider_services", "action"], ["provider_services", "provider_decision"], ["audit_programs", "authority_report"], ["provider_quarter", "action"]])
      expect(closableByHand(task(t, k))).toBe(true);
    expect(closableByHand(task("regulation_revisions", "regulation_review"))).toBe(false);
  });
});

function fakeDb(tables: Record<string, Record<string, string>[]>, failing: string[] = []) {
  const asked: string[] = [];
  const db = {
    from: (table: string) => ({
      select: () => ({
        in: async (_: string, ids: string[]) => {
          asked.push(table);
          if (failing.includes(table)) return { data: null, error: { message: "yetki yok" } };
          return { data: (tables[table] ?? []).filter((r) => ids.includes(r.id)), error: null };
        },
      }),
    }),
  } as unknown as SupabaseClient;
  return { db, asked };
}

describe("resolveTargets", () => {
  const items = [
    task("finding_effectiveness_checks", "effectiveness", "c1"),
    task("provider_approvals", "provider_approval", "o1"),
    task("provider_status_events", "provider_decision", "e1"),
    task("provider_services", "action", "h2"),
    task("provider_services", "action", "gizli"),
    task("provider_overdue", "provider_decision", "f9"),
    task("provider_overdue", "provider_decision", "a9"),
  ];
  const tables = {
    finding_effectiveness_checks: [{ id: "c1", finding_id: "f1" }],
    provider_approvals: [{ id: "o1", service_id: "h1" }],
    provider_status_events: [{ id: "e1", service_id: "h2" }],
    provider_services: [{ id: "h1", provider_id: "p1" }, { id: "h2", provider_id: "p2" }],
    findings: [{ id: "f9" }],
    audits: [{ id: "a9" }],
  };

  it("her tabloyu bir kez sorar; görünmeyen kayıt haritada yoktur", async () => {
    const { db, asked } = fakeDb(tables);
    expect(Object.fromEntries(await resolveTargets(db, items))).toEqual({
      c1: { findingId: "f1" },
      o1: { providerId: "p1", serviceId: "h1" },
      e1: { providerId: "p2", serviceId: "h2" },
      h2: { providerId: "p2", serviceId: "h2" },
      f9: { findingId: "f9" },
      a9: { auditId: "a9" },
    });
    expect(asked.length).toBe(new Set(asked).size);
  });

  it("sorgu hatasında fırlatmaz; dolaylı görev yoksa sorgu yapmaz", async () => {
    expect((await resolveTargets(fakeDb(tables, ["provider_services"]).db, items)).has("o1")).toBe(false);
    const { db, asked } = fakeDb(tables);
    await resolveTargets(db, [task("findings")]);
    expect(asked).toEqual([]);
  });
});
