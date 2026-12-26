"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";
import { LEVELS, SOURCES } from "@/lib/findings/labels";
import { auditRowUrl } from "@/lib/audits/labels";

export type ActionState = { error: string | null; ok?: boolean };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const FAILED = "İşlem kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";

function field(formData: FormData, key: string): string {
  const v = formData.get(key);
  return typeof v === "string" ? v.trim() : "";
}

function refresh(findingId?: string) {
  revalidatePath("/bulgular");
  revalidatePath("/tasks");
  if (findingId) revalidatePath(`/bulgular/${findingId}`);
}

// Tüm işlemler kullanıcının kendi oturumuyla çalışır; yetki, aal2, vade ve durum kuralları veritabanında uygulanır.

export async function createArea(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const code = field(formData, "code").toUpperCase();
  const name = field(formData, "name");
  const managerId = field(formData, "manager_id");
  const interval = Number(field(formData, "max_interval_months") || "24");
  if (!/^[A-Z0-9-]+$/.test(code)) return { error: "Kod yalnız büyük harf, rakam ve tire içerebilir." };
  if (!name) return { error: "Saha adını yazın." };
  if (!UUID.test(managerId)) return { error: "Saha sorumlusunu seçin." };
  if (!Number.isInteger(interval) || interval < 1 || interval > 24) return { error: "Denetim aralığı 1 ile 24 ay arasında olmalı." };

  const supabase = await createClient();
  const { error } = await supabase.from("audit_areas").insert({ code, name, manager_id: managerId, max_interval_months: interval });
  if (error) {
    console.error("saha ekleme başarısız:", error.message);
    return { error: error.code === "23505" ? "Bu kodla bir saha zaten var." : userMessage(error, FAILED) };
  }
  revalidatePath("/bulgular/sahalar");
  return { error: null, ok: true };
}

// İdari sorumlu değişikliği: açık denetimin baş denetçisi sorumlu yapılamaz (veritabanı kuralı, 9(7)).
export async function setAreaManager(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const areaId = field(formData, "area_id");
  const managerId = field(formData, "manager_id");
  if (!UUID.test(areaId) || !UUID.test(managerId)) return { error: "Saha sorumlusunu seçin." };
  const supabase = await createClient();
  const { error } = await supabase.from("audit_areas").update({ manager_id: managerId }).eq("id", areaId);
  if (error) {
    console.error("saha sorumlusu değiştirme başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  revalidatePath("/bulgular/sahalar");
  revalidatePath("/denetim/formlar");
  revalidatePath("/denetim");
  return { error: null, ok: true };
}

export async function createFinding(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const source = field(formData, "source");
  const level = field(formData, "level");
  const areaId = field(formData, "area_id");
  const ownerId = field(formData, "owner_id");
  const title = field(formData, "title");
  const description = field(formData, "description");
  const evidence = field(formData, "evidence");
  const dueDate = field(formData, "due_date");
  const revisionId = field(formData, "revision_id");
  const ref = field(formData, "ref");
  const auditId = field(formData, "audit_id");
  const itemId = field(formData, "item_id");
  const relatedId = field(formData, "related_finding_id");

  if ((auditId && !UUID.test(auditId)) || (itemId && !UUID.test(itemId)) || (relatedId && !UUID.test(relatedId))) return { error: FAILED };
  if (!(SOURCES as readonly string[]).includes(source) || !(LEVELS as readonly string[]).includes(level)) return { error: FAILED };
  if (!UUID.test(areaId)) return { error: "Denetim sahasını seçin." };
  if (!UUID.test(ownerId)) return { error: "Sorumluyu seçin." };
  if (!title || !description) return { error: "Başlık ve açıklama zorunludur." };
  if (dueDate && !DATE.test(dueDate)) return { error: "Vade tarihi geçersiz." };
  if ((revisionId && !UUID.test(revisionId)) || (ref && !revisionId)) return { error: "Madde için önce mevzuatı seçin." };

  const supabase = await createClient();
  let requirementId: string | null = null;
  const requirementIdField = field(formData, "requirement_id");
  if (requirementIdField) {
    if (!UUID.test(requirementIdField)) return { error: FAILED };
    requirementId = requirementIdField;
  } else if (revisionId) {
    if (!ref) return { error: "Mevzuat seçildiyse madde numarasını yazın (ör. Madde 9(4))." };
    const { data, error } = await supabase.from("requirements").select("id").eq("revision_id", revisionId).eq("ref", ref).maybeSingle();
    if (error || !data) return { error: `Seçilen mevzuatta "${ref}" maddesi bulunamadı.` };
    requirementId = data.id;
  }

  const { data, error } = await supabase
    .from("findings")
    .insert({
      source, level, area_id: areaId, owner_id: ownerId, title, description,
      evidence: evidence || null, due_date: dueDate || null, requirement_id: requirementId,
      ...(auditId ? { audit_id: auditId } : {}),
      ...(relatedId ? { related_finding_id: relatedId } : {}),
    })
    .select("id")
    .single();
  if (error || !data) {
    if (error) console.error("bulgu ekleme başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  if (auditId && itemId) {
    // Kontrol formu satırını bulguya bağla; başarısızsa bulgu yine açıktır, satır denetim ekranından bağlanır.
    const { error: linkError } = await supabase
      .from("audit_checklist_items").update({ finding_id: data.id }).eq("id", itemId).eq("audit_id", auditId);
    if (linkError) console.error("form satırı bağlanamadı:", linkError.message);
    revalidatePath(`/denetim/${auditId}`);
  }
  refresh();
  // Denetim satırından açılan bulgudan sonra denetçi formun kaldığı yerine döner.
  redirect(auditId && itemId ? auditRowUrl(auditId, itemId) : `/bulgular/${data.id}`);
}

const CAP_FIELDS = ["root_cause", "correction", "corrective_action", "preventive_action"] as const;

export async function saveCap(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const targetDate = field(formData, "target_date");
  if (!UUID.test(findingId)) return { error: FAILED };
  if (targetDate && !DATE.test(targetDate)) return { error: "Hedef tarih geçersiz." };
  const values: Record<string, string | null> = { target_date: targetDate || null };
  for (const k of CAP_FIELDS) values[k] = field(formData, k) || null;

  const supabase = await createClient();
  const { data: existing } = await supabase.from("corrective_actions").select("id").eq("finding_id", findingId).maybeSingle();
  const { error } = existing
    ? await supabase.from("corrective_actions").update(values).eq("id", existing.id)
    : await supabase.from("corrective_actions").insert({ finding_id: findingId, ...values });
  if (error) {
    console.error("CAP kaydı başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  const submit = field(formData, "intent") === "submit";
  if (submit) {
    const { error: e2 } = await supabase.rpc("submit_cap", { p_finding: findingId });
    if (e2) {
      refresh(findingId);
      return { error: `Taslak kaydedildi ancak sunulamadı: ${userMessage(e2, FAILED)}` };
    }
  }
  refresh(findingId);
  return { error: null, ok: true };
}

async function callRpc(name: string, args: Record<string, unknown>, findingId: string): Promise<ActionState> {
  const supabase = await createClient();
  const { error } = await supabase.rpc(name, args);
  if (error) {
    console.error(`${name} başarısız:`, error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(findingId);
  return { error: null, ok: true };
}

export async function reviewCap(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const decision = field(formData, "decision");
  const note = field(formData, "note");
  if (!UUID.test(findingId) || !["approve", "reject"].includes(decision)) return { error: FAILED };
  if (decision === "reject" && !note) return { error: "Ret için gerekçe yazın." };
  return callRpc("review_cap", { p_finding: findingId, p_approve: decision === "approve", p_note: note || null }, findingId);
}

export async function markImplemented(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const note = field(formData, "note");
  if (!UUID.test(findingId)) return { error: FAILED };
  if (!note) return { error: "Yapılanları ve kanıtı yazın." };
  return callRpc("mark_cap_implemented", { p_finding: findingId, p_note: note }, findingId);
}

export async function verifyFinding(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const decision = field(formData, "decision");
  const note = field(formData, "note");
  if (!UUID.test(findingId) || !["effective", "ineffective"].includes(decision)) return { error: FAILED };
  if (!note) return { error: "Doğrulama açıklamasını yazın." };
  return callRpc("verify_finding", { p_finding: findingId, p_effective: decision === "effective", p_note: note }, findingId);
}

export async function recordEffectiveness(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const decision = field(formData, "decision");
  const note = field(formData, "note");
  const level = field(formData, "level");
  if (!UUID.test(findingId) || !["effective", "ineffective"].includes(decision)) return { error: FAILED };
  if (!note) return { error: "Değerlendirme açıklamasını yazın." };
  const effective = decision === "effective";
  if (!effective && !["seviye_1", "seviye_2"].includes(level)) return { error: "Yeni bulgunun seviyesini seçin." };
  return callRpc("record_effectiveness",
    { p_finding: findingId, p_effective: effective, p_note: note, p_level: effective ? null : level }, findingId);
}

export async function enableEscalation(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const ids = formData.getAll("reviewed").map(String);
  if (ids.some((x) => !UUID.test(x))) return { error: FAILED };
  if (field(formData, "confirm") !== "on") return { error: "Listeyi incelediğinizi işaretleyin." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("enable_level_escalation", { p_reviewed: ids });
  if (error) {
    console.error("enable_level_escalation başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh();
  revalidatePath("/bulgular/yukseltme");
  return { error: null, ok: true };
}

export async function requestExtension(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const date = field(formData, "requested_due_date");
  const reason = field(formData, "reason");
  if (!UUID.test(findingId)) return { error: FAILED };
  if (!DATE.test(date)) return { error: "İstenen vadeyi seçin." };
  if (!reason) return { error: "Gerekçe zorunludur." };
  const supabase = await createClient();
  const { error } = await supabase.from("finding_extensions").insert({ finding_id: findingId, requested_due_date: date, reason });
  if (error) {
    console.error("ek süre talebi başarısız:", error.message);
    return { error: error.code === "23505" ? "Bu bulgu için karar bekleyen bir talep zaten var." : userMessage(error, FAILED) };
  }
  refresh(findingId);
  return { error: null, ok: true };
}

export async function decideExtension(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const findingId = field(formData, "finding_id");
  const extensionId = field(formData, "extension_id");
  const decision = field(formData, "decision");
  const note = field(formData, "note");
  if (!UUID.test(findingId) || !UUID.test(extensionId) || !["approve", "reject"].includes(decision)) return { error: FAILED };
  if (decision === "reject" && !note) return { error: "Ret için gerekçe yazın." };
  return callRpc("decide_extension", { p_extension: extensionId, p_approve: decision === "approve", p_note: note || null }, findingId);
}
