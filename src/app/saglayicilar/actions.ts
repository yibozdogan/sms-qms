"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";
import { documentFrom } from "@/lib/providers/documents";

export type ActionState = { error: string | null; ok?: boolean };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const FAILED = "İşlem kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";

function text(form: FormData, key: string): string {
  const v = form.get(key);
  return typeof v === "string" ? v.trim() : "";
}
const pick = <K extends string>(form: FormData, ...keys: K[]) => Object.fromEntries(keys.map((k) => [k, text(form, k)])) as Record<K, string>;
const yesNo = (v: string): boolean | null => (v === "evet" ? true : v === "hayir" ? false : null);

// Bütün işlemler kullanıcının kendi oturumuyla çalışır; yetki ve kurallar veritabanı fonksiyonlarında zorlanır.
async function call(fn: string, args: Record<string, unknown>): Promise<ActionState & { data?: unknown }> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc(fn, args);
  if (error) {
    console.error(`${fn} başarısız:`, error.message);
    return { error: userMessage(error, FAILED) };
  }
  revalidatePath("/saglayicilar", "layout");
  revalidatePath("/tasks");
  return { error: null, ok: true, data };
}

/** Hizmet kaydına bağlı işlem: kayıt numarasını denetler, sonucu ekrana uygun döndürür. */
async function onService(form: FormData, fn: string, args: Record<string, unknown>): Promise<ActionState> {
  const service = text(form, "service_id");
  if (!UUID.test(service)) return { error: FAILED };
  const { error, ok } = await call(fn, { p_service: service, ...args });
  return { error, ok };
}

export async function setupAreas(form: FormData): Promise<ActionState> {
  const { error, ok } = await call("setup_provider_areas", { p_managers: pick(form, "HS-MRO", "HS-EGT", "HS-YER", "HS-DSP") });
  return { error, ok };
}

export async function addHoliday(form: FormData): Promise<ActionState> {
  const day = text(form, "day");
  const name = text(form, "name");
  if (!DATE.test(day) || !name) return { error: "Tatilin gününü ve adını yazın." };
  const supabase = await createClient();
  const { error } = await supabase.from("public_holidays").insert({ day, name, religious: form.get("religious") === "on" });
  if (error) return { error: error.code === "23505" ? "Bu gün zaten kayıtlı." : userMessage(error, FAILED) };
  revalidatePath("/saglayicilar/ayarlar");
  return { error: null, ok: true };
}

export async function removeHoliday(form: FormData): Promise<ActionState> {
  const id = text(form, "id");
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { data, error } = await supabase.from("public_holidays").delete().eq("id", id).select("id");
  if (error || data?.length !== 1) return { error: FAILED };
  revalidatePath("/saglayicilar/ayarlar");
  return { error: null, ok: true };
}

export async function addService(form: FormData): Promise<ActionState> {
  const p = {
    ...pick(form, "provider_id", "name", "country", "city", "contact", "service_type", "scope", "approval_state", "note"),
    provider_id: text(form, "provider_id") || null,
    station: text(form, "station").toUpperCase(),
    tier: text(form, "tier") || "1",
    contract_needs_authority: text(form, "contract_needs_authority") !== "hayir",
  };
  if (!p.service_type || !p.scope || !p.approval_state) return { error: "Hizmet türünü, kapsamı ve onay durumunu girin." };
  if (!p.provider_id && !(p.name && p.country && p.city)) return { error: "Firmanın unvanını, ülkesini ve şehrini girin." };
  const result = await call("add_provider_service", { p });
  if (result.error) return { error: result.error };
  const supabase = await createClient();
  const { data } = await supabase.from("provider_services").select("provider_id").eq("id", result.data as string).maybeSingle();
  redirect(data ? `/saglayicilar/firmalar/${data.provider_id}?hizmet=${result.data}` : "/saglayicilar/firmalar");
}

export async function addApproval(form: FormData): Promise<ActionState> {
  const p = {
    ...pick(form, "name", "authority", "number", "scope", "valid_until", "replaces_id"),
    indefinite: form.get("indefinite") === "on",
    required: form.get("optional") !== "on",
  };
  if (!p.valid_until && !p.indefinite) return { error: 'Geçerlilik tarihini girin veya "süresiz" seçin.' };
  if (p.valid_until && p.indefinite) return { error: "Süresiz onayda geçerlilik tarihini boş bırakın." };
  return onService(form, "add_provider_approval", { p, p_doc: documentFrom(form, "belge") });
}

export async function checkApproval(form: FormData): Promise<ActionState> {
  const approval = text(form, "approval_id");
  const valid = yesNo(text(form, "valid"));
  if (!UUID.test(approval) || valid === null) return { error: "Onayın hâlâ geçerli olup olmadığını seçin." };
  const { error, ok } = await call("check_provider_approval", {
    p_approval: approval, p_method: text(form, "method"), p_valid: valid, p_note: text(form, "note"), p_doc: documentFrom(form, "belge"),
  });
  return { error, ok };
}

export async function saveContract(form: FormData): Promise<ActionState> {
  const needs = yesNo(text(form, "needs_authority"));
  return onService(form, "save_provider_contract", {
    p: { ...pick(form, "no", "date", "internal_no", "ends_on", "started_on", "authority_approved_on"), ...(needs === null ? {} : { needs_authority: needs }) },
    p_doc: documentFrom(form, "sozlesme"), p_authority_doc: documentFrom(form, "shgm"),
  });
}

export async function addDocument(form: FormData): Promise<ActionState> {
  return onService(form, "add_provider_document", { p_type: text(form, "type"), p_doc: documentFrom(form, "belge") });
}

export async function voidDocument(form: FormData): Promise<ActionState> {
  const document = text(form, "document_id");
  if (!UUID.test(document)) return { error: FAILED };
  const { error, ok } = await call("void_provider_document", { p_document: document, p_reason: text(form, "reason") });
  return { error, ok };
}

export async function addReport(form: FormData): Promise<ActionState> {
  return onService(form, "add_provider_report", {
    p: { ...pick(form, "organisation", "title", "report_date", "authority_notified_on"), findings_access: form.get("findings_access") === "on" },
    p_doc: documentFrom(form, "belge"),
  });
}

export async function objectReport(form: FormData): Promise<ActionState> {
  const report = text(form, "report_id");
  const on = text(form, "on");
  if (!UUID.test(report) || !DATE.test(on)) return { error: "İtiraz tarihini girin." };
  const { error, ok } = await call("object_provider_report", { p_report: report, p_on: on });
  return { error, ok };
}

export async function addFeedback(form: FormData): Promise<ActionState> {
  return onService(form, "add_provider_feedback", {
    p: { ...pick(form, "occurred_on", "description", "assessment"), station: text(form, "station").toUpperCase() }, p_doc: documentFrom(form, "belge"),
  });
}

export async function decideStatus(form: FormData): Promise<ActionState> {
  const impact = yesNo(text(form, "impact"));
  return onService(form, "decide_provider_status", {
    p: { ...pick(form, "status", "note", "follow_up_on", "method", "evaluated_on", "report_no", "impact_note", "last_event_id"), impact },
    p_doc: documentFrom(form, "belge"),
  });
}

export async function decideOperation(form: FormData): Promise<ActionState> {
  return onService(form, "decide_provider_operation", {
    p_decision: text(form, "decision"), p_note: text(form, "note"), p_last_event: text(form, "last_event_id") || null, p_doc: documentFrom(form, "belge"),
  });
}
