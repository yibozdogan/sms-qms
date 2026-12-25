"use server";

import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";
import { PROVIDER_RESULTS } from "@/lib/audits/labels";
import { REPORT_CHECKS } from "@/lib/providers/audits";
import { documentFrom } from "@/lib/providers/documents";
import { DATE, FAILED, UUID, call, onAudit, onRecord, onService, pick, text, type ActionState } from "./action-helpers";

// ---- Planlama ----

export async function planAudit(form: FormData): Promise<ActionState> {
  const p = pick(form, "purpose", "method", "planned_date", "lead_auditor_id", "unscheduled_reason");
  if (!DATE.test(p.planned_date) || !UUID.test(p.lead_auditor_id)) return { error: "Tarihi ve baş denetçiyi seçin." };
  return onService(form, "plan_provider_audit", { p });
}

export async function changeAudit(form: FormData): Promise<ActionState> {
  const p = pick(form, "method", "planned_date", "lead_auditor_id", "reason");
  if (!DATE.test(p.planned_date) || !UUID.test(p.lead_auditor_id)) return { error: "Tarihi ve baş denetçiyi seçin." };
  return onAudit(form, "change_provider_audit", { p });
}

export async function cancelAudit(form: FormData): Promise<ActionState> {
  return onAudit(form, "cancel_provider_audit", { p_code: text(form, "code"), p_note: text(form, "note") });
}

export async function extendInterval(form: FormData): Promise<ActionState> {
  return onService(form, "extend_provider_interval", { p_low_risk: form.get("low_risk") === "on", p_reason: text(form, "reason") });
}

export async function reportTraffic(form: FormData): Promise<ActionState> {
  return onService(form, "report_station_traffic", { p_note: text(form, "note") });
}

// ---- Denetimin yapılması ----

export async function startAudit(form: FormData): Promise<ActionState> {
  return onAudit(form, "start_audit", {});
}

export type Answer = { auditId: string; itemId: string; result: string | null; note: string; level: string | null };

/** Kendiliğinden kayıt: sayfayı yenilemez, yalnız satırı yazar. */
export async function saveAnswer(a: Answer): Promise<ActionState> {
  if (!UUID.test(a.auditId) || !UUID.test(a.itemId)) return { error: FAILED };
  if (a.result !== null && !(PROVIDER_RESULTS as readonly string[]).includes(a.result)) return { error: FAILED };
  if (a.level !== null && a.level !== "seviye_1" && a.level !== "seviye_2") return { error: FAILED };
  const supabase = await createClient();
  const { data, error } = await supabase.from("audit_checklist_items")
    .update({ result: a.result, evidence_note: a.note.trim() || null, proposed_level: a.result === "uygunsuz" ? a.level : null })
    .eq("id", a.itemId).eq("audit_id", a.auditId).select("id");
  if (error) {
    console.error("denetim yanıtı kaydedilemedi:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  return data.length === 1 ? { error: null, ok: true } : { error: FAILED };
}

export async function reportLevel1(itemId: string, description: string): Promise<ActionState> {
  if (!UUID.test(itemId)) return { error: FAILED };
  if (!description.trim()) return { error: "Önce bulguyu yazın." };
  const { error, ok } = await call("report_level1_now", { p_item: itemId, p_description: description });
  return { error, ok };
}

export async function addObservation(form: FormData): Promise<ActionState> {
  return onAudit(form, "add_audit_observation", { p_title: text(form, "title"), p_description: text(form, "description") });
}

export async function addQuestionnaire(form: FormData): Promise<ActionState> {
  return onAudit(form, "add_audit_questionnaire", { p_doc: documentFrom(form, "belge") });
}

export async function finishAudit(auditId: string, performedOn: string): Promise<ActionState> {
  if (!UUID.test(auditId) || !DATE.test(performedOn)) return { error: "Denetimin yapıldığı günü seçin." };
  const { error, ok } = await call("finish_provider_audit", { p_audit: auditId, p_performed_on: performedOn });
  return { error, ok };
}

// ---- Rapor ----

const reportFrom = (form: FormData) => ({
  ...pick(form, "summary", "representatives", "auditors", "expert", "documents", "relied_report", "technical_result"),
  checks: Object.fromEntries(REPORT_CHECKS.map(([k]) => [k, text(form, `check_${k}`)])),
});

export async function submitReport(form: FormData): Promise<ActionState> {
  return onAudit(form, "submit_provider_report", { p: reportFrom(form) });
}

export async function approveReport(form: FormData): Promise<ActionState> {
  return onAudit(form, "decide_provider_report", { p_approve: true, p_note: null });
}

export async function returnReport(form: FormData): Promise<ActionState> {
  return onAudit(form, "decide_provider_report", { p_approve: false, p_note: text(form, "note") });
}

export async function reviseReport(form: FormData): Promise<ActionState> {
  return onAudit(form, "revise_provider_report", { p: reportFrom(form), p_reason: text(form, "reason") });
}

// ---- Bulgular ----

export async function addFinding(form: FormData): Promise<ActionState> {
  return onService(form, "add_provider_finding", { p: pick(form, "level", "title", "description") });
}

export async function confirmDelivery(form: FormData): Promise<ActionState> {
  const on = text(form, "on");
  if (!DATE.test(on)) return { error: "Teslim tarihini seçin." };
  return onRecord(form, "finding_id", "p_finding", "confirm_finding_delivery", { p_on: on });
}

export async function addFindingDocument(form: FormData): Promise<ActionState> {
  return onRecord(form, "finding_id", "p_finding", "add_provider_finding_document", { p_doc: documentFrom(form, "belge") });
}
