"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";
import type { ActionState } from "@/app/bulgular/actions";
import { CHECKLIST_RESULTS, INTERNAL_AUDIT_TYPES, findingFormUrl, needsFinding } from "@/lib/audits/labels";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const FAILED = "İşlem kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";

function field(formData: FormData, key: string): string {
  const v = formData.get(key);
  return typeof v === "string" ? v.trim() : "";
}

function refresh(auditId?: string) {
  revalidatePath("/denetim");
  revalidatePath("/denetim/formlar");
  revalidatePath("/tasks");
  if (auditId) revalidatePath(`/denetim/${auditId}`);
}

async function done(error: { code?: string; message: string } | null, what: string, auditId?: string): Promise<ActionState> {
  if (error) {
    console.error(`${what} başarısız:`, error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(auditId);
  return { error: null, ok: true };
}

// Tüm işlemler kullanıcının kendi oturumuyla çalışır; yetki, bağımsızlık ve tarih kuralları veritabanında uygulanır.

export async function createProgram(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const title = field(formData, "title");
  const start = field(formData, "period_start");
  const end = field(formData, "period_end");
  if (!title || !DATE.test(start) || !DATE.test(end)) return { error: "Başlık ve dönem tarihleri zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.from("audit_programs").insert({ title, period_start: start, period_end: end });
  if (error?.code === "23514") return { error: "Program en az 12, en çok 24 aylık dönemi kapsamalı (SHT-UYUMLULUK İZLEME 9(2))." };
  return done(error, "program ekleme");
}

export async function approveProgram(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "program_id");
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.rpc("approve_audit_program", { p_program: id });
  return done(error, "program onayı");
}

export async function planAudit(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const programId = field(formData, "program_id");
  const areaId = field(formData, "area_id");
  const type = field(formData, "type");
  const title = field(formData, "title");
  const date = field(formData, "planned_date");
  const lead = field(formData, "lead_auditor_id");
  if (!(INTERNAL_AUDIT_TYPES as readonly string[]).includes(type)) return { error: FAILED };
  if (!UUID.test(areaId) || !UUID.test(lead)) return { error: "Saha ve baş denetçiyi seçin." };
  if (programId && !UUID.test(programId)) return { error: FAILED };
  if (type === "planli" && !programId) return { error: "Planlı denetim bir programa bağlı olmalı." };
  if (!title || !DATE.test(date)) return { error: "Başlık ve tarih zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.from("audits").insert({
    program_id: programId || null, area_id: areaId, type, title, planned_date: date, lead_auditor_id: lead,
  });
  return done(error, "denetim planlama");
}

export async function rescheduleAudit(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "audit_id");
  const date = field(formData, "planned_date");
  const reason = field(formData, "reason");
  if (!UUID.test(id) || !DATE.test(date)) return { error: "Yeni tarihi seçin." };
  if (!reason) return { error: "Gerekçe zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.from("audits").update({ planned_date: date, reschedule_reason: reason }).eq("id", id);
  return done(error, "yeniden planlama", id);
}

export async function changeLead(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "audit_id");
  const lead = field(formData, "lead_auditor_id");
  if (!UUID.test(id) || !UUID.test(lead)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.from("audits").update({ lead_auditor_id: lead }).eq("id", id);
  return done(error, "denetçi değişikliği", id);
}

export async function startAudit(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "audit_id");
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.rpc("start_audit", { p_audit: id });
  return done(error, "denetim başlatma", id);
}

export async function cancelAudit(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "audit_id");
  const reason = field(formData, "reason");
  if (!UUID.test(id)) return { error: FAILED };
  if (!reason) return { error: "İptal gerekçesi zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("cancel_audit", { p_audit: id, p_reason: reason });
  return done(error, "denetim iptali", id);
}

export async function reportAudit(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "audit_id");
  const summary = field(formData, "summary");
  if (!UUID.test(id)) return { error: FAILED };
  if (!summary) return { error: "Rapor özeti zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("report_audit", { p_audit: id, p_summary: summary });
  return done(error, "denetim raporu", id);
}

export async function answerItem(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const auditId = field(formData, "audit_id");
  const itemId = field(formData, "item_id");
  const result = field(formData, "result");
  const evidence = field(formData, "evidence_note");
  if (!UUID.test(auditId) || !UUID.test(itemId)) return { error: FAILED };
  if (result && !(CHECKLIST_RESULTS as readonly string[]).includes(result)) return { error: FAILED };
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("audit_checklist_items")
    .update({ result: result || null, evidence_note: evidence || null })
    .eq("id", itemId)
    .eq("audit_id", auditId)
    .select("id, finding_id");
  if (!error && (!data || data.length !== 1)) return { error: FAILED };
  const state = await done(error, "form yanıtı", auditId);
  // Uygunsuz veya Gözlem işaretlenen ve henüz bulguya bağlanmamış satırda bulgu formu kendiliğinden açılır.
  if (state.ok && needsFinding(result, data?.[0]?.finding_id ?? null)) redirect(findingFormUrl(auditId, itemId));
  return state;
}

export async function createTemplate(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const areaId = field(formData, "area_id");
  const title = field(formData, "title");
  if (!UUID.test(areaId) || !title) return { error: "Saha ve form adı zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.from("checklist_templates").insert({ area_id: areaId, title });
  if (error?.code === "23505") return { error: "Bu sahanın zaten etkin bir formu var." };
  return done(error, "form ekleme");
}

export async function addQuestion(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const templateId = field(formData, "template_id");
  const question = field(formData, "question");
  const revisionId = field(formData, "revision_id");
  const ref = field(formData, "ref");
  if (!UUID.test(templateId) || !question) return { error: "Soru metni zorunludur." };
  const supabase = await createClient();
  let requirementId: string | null = null;
  if (revisionId) {
    if (!UUID.test(revisionId) || !ref) return { error: "Mevzuat seçildiyse madde numarasını yazın." };
    const { data } = await supabase.from("requirements").select("id").eq("revision_id", revisionId).eq("ref", ref).maybeSingle();
    if (!data) return { error: `Seçilen mevzuatta "${ref}" maddesi bulunamadı.` };
    requirementId = data.id;
  }
  const { data: last } = await supabase
    .from("checklist_template_items").select("sort_order").eq("template_id", templateId)
    .order("sort_order", { ascending: false }).limit(1).maybeSingle();
  const { error } = await supabase.from("checklist_template_items").insert({
    template_id: templateId, question, requirement_id: requirementId, sort_order: (last?.sort_order ?? 0) + 1,
  });
  return done(error, "soru ekleme");
}

export async function toggleQuestion(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "item_id");
  const active = field(formData, "active") === "true";
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.from("checklist_template_items").update({ active }).eq("id", id);
  return done(error, "soru güncelleme");
}

export async function authorizeAuditor(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const auditorId = field(formData, "auditor_id");
  const areaId = field(formData, "area_id");
  const note = field(formData, "note");
  if (!UUID.test(auditorId) || !UUID.test(areaId)) return { error: "Denetçi ve sahayı seçin." };
  const supabase = await createClient();
  const { error } = await supabase
    .from("auditor_authorizations")
    .upsert({ auditor_id: auditorId, area_id: areaId, note: note || null, active: true }, { onConflict: "auditor_id,area_id" });
  return done(error, "denetçi yetkisi");
}

export async function revokeAuditor(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "authorization_id");
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.from("auditor_authorizations").update({ active: false }).eq("id", id);
  return done(error, "denetçi yetkisi kaldırma");
}

// ---- Soru bankası ----

const CODE = /^[A-Z0-9-]+$/;

// Bankadan form: seçilen sorular ve otoriteler; sahanın önceki etkin formu pasifleşir (veritabanı kuralı).
export async function createTemplateFromBank(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const areaId = field(formData, "area_id");
  const title = field(formData, "title");
  const questions = formData.getAll("question_id").filter((v): v is string => typeof v === "string" && UUID.test(v));
  const authorities = formData.getAll("authority").filter((v): v is string => typeof v === "string" && CODE.test(v));
  if (!UUID.test(areaId) || !title) return { error: "Saha ve form adı zorunludur." };
  if (questions.length === 0) return { error: "En az bir soru seçin." };
  if (authorities.length === 0) return { error: "En az bir otorite seçin." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("create_checklist_template", {
    p_area: areaId, p_title: title, p_questions: questions, p_authorities: authorities,
  });
  if (error) return done(error, "bankadan form");
  refresh();
  redirect("/denetim/formlar");
}

export async function addBankQuestion(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const topic = field(formData, "topic").toUpperCase();
  const question = field(formData, "question");
  if (!CODE.test(topic) || !question) return { error: "Konu (ör. SMS) ve soru metni zorunludur." };
  const supabase = await createClient();
  const { data: last } = await supabase.from("checklist_questions").select("sort_order").eq("topic", topic)
    .order("sort_order", { ascending: false }).limit(1).maybeSingle();
  const next = (last?.sort_order ?? 0) + 1;
  const { error } = await supabase.from("checklist_questions").insert({
    key: `${topic}-${String(next).padStart(2, "0")}`, topic, sort_order: next, question,
    section: field(formData, "section") || null, checkpoints: field(formData, "checkpoints") || null, evidence: field(formData, "evidence") || null,
  });
  if (error?.code === "23505") return { error: "Bu anahtarla bir soru zaten var; sayfayı yenileyip tekrar deneyin." };
  revalidatePath("/denetim/formlar/banka");
  return done(error, "banka sorusu");
}

export async function toggleBankQuestion(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "question_id");
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.from("checklist_questions").update({ active: field(formData, "active") === "true" }).eq("id", id);
  revalidatePath("/denetim/formlar/banka");
  return done(error, "banka sorusu güncelleme");
}

export async function addBankRef(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const questionId = field(formData, "question_id");
  const revisionId = field(formData, "revision_id");
  const ref = field(formData, "ref");
  const note = field(formData, "note");
  if (!UUID.test(questionId) || !UUID.test(revisionId) || !ref) return { error: "Mevzuat ve madde numarası zorunludur." };
  const supabase = await createClient();
  const { data: req } = await supabase.from("requirements").select("id").eq("revision_id", revisionId).eq("ref", ref).maybeSingle();
  if (!req) return { error: `Seçilen mevzuatta "${ref}" maddesi bulunamadı.` };
  const { data: existing } = await supabase.from("checklist_question_refs").select("id")
    .eq("question_id", questionId).eq("requirement_id", req.id).maybeSingle();
  if (existing) {
    const { error } = await supabase.from("checklist_question_refs").update({ active: true, note: note || null }).eq("id", existing.id);
    revalidatePath("/denetim/formlar/banka");
    return done(error, "banka referansı");
  }
  const { data: last } = await supabase.from("checklist_question_refs").select("sort_order").eq("question_id", questionId)
    .order("sort_order", { ascending: false }).limit(1).maybeSingle();
  const { error } = await supabase.from("checklist_question_refs").insert({
    question_id: questionId, requirement_id: req.id, sort_order: (last?.sort_order ?? 0) + 1, note: note || null,
  });
  revalidatePath("/denetim/formlar/banka");
  return done(error, "banka referansı");
}

export async function deactivateBankRef(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "ref_id");
  if (!UUID.test(id)) return { error: FAILED };
  const supabase = await createClient();
  const { error } = await supabase.from("checklist_question_refs").update({ active: false }).eq("id", id);
  revalidatePath("/denetim/formlar/banka");
  return done(error, "banka referansı kaldırma");
}

// ---- Kanıt dosyaları ----

// Dosya tarayıcıdan doğrudan Storage'a yüklenir (sunucu işlemi boyut sınırına takılmasın diye); burada yalnız kaydı yazılır.
// Yolun satıra ait olduğu ve dosyanın gerçekten yüklendiği veritabanında denetlenir.
export async function recordEvidence(input: { auditId: string; itemId: string; path: string; fileName: string; size: number; contentType: string }): Promise<ActionState> {
  if (!UUID.test(input.auditId) || !UUID.test(input.itemId) || !input.path.startsWith(`${input.auditId}/${input.itemId}/`)) {
    return { error: FAILED };
  }
  const supabase = await createClient();
  const { error } = await supabase.from("audit_evidence_files").insert({
    item_id: input.itemId, storage_path: input.path, file_name: input.fileName.slice(0, 200),
    size_bytes: Number.isFinite(input.size) ? input.size : null, content_type: input.contentType || null,
  });
  return done(error, "kanıt dosyası", input.auditId);
}
