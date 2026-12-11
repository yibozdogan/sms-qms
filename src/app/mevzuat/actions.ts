"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";

export type ActionState = { error: string | null };
export type AcceptState = { error: string | null; accepted: number | null };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FAILED = "İşlem kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";
const VERIFICATIONS = ["verified", "rejected", "unverified"];
const APPLICABILITIES = ["undetermined", "applicable", "not_applicable"];

function field(formData: FormData, key: string): string {
  const v = formData.get(key);
  return typeof v === "string" ? v.trim() : "";
}

function refresh(revisionId: string) {
  revalidatePath("/mevzuat");
  revalidatePath(`/mevzuat/${revisionId}`);
}

// Tüm işlemler kullanıcının kendi oturumuyla çalışır; yetki, aal2 ve iş kuralları veritabanında uygulanır.
export async function setVerification(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "id");
  const revisionId = field(formData, "revisionId");
  const verification = field(formData, "verification");
  const note = field(formData, "note");
  if (!UUID.test(id) || !UUID.test(revisionId) || !VERIFICATIONS.includes(verification)) return { error: FAILED };
  if (verification === "rejected" && !note) return { error: "Ret için gerekçe yazın." };

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("requirements")
    .update({ verification, verification_note: note || null })
    .eq("id", id)
    .eq("revision_id", revisionId)
    .select("id");
  if (error || !data || data.length !== 1) {
    if (error) console.error("madde doğrulama başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  return { error: null };
}

export async function setApplicability(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "id");
  const revisionId = field(formData, "revisionId");
  const applicability = field(formData, "applicability");
  const note = field(formData, "note");
  if (!UUID.test(id) || !UUID.test(revisionId) || !APPLICABILITIES.includes(applicability)) return { error: FAILED };
  if (applicability === "not_applicable" && !note) return { error: "Uygulanmaz kararı için gerekçe yazın." };

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("requirements")
    .update({ applicability, applicability_note: note || null })
    .eq("id", id)
    .eq("revision_id", revisionId)
    .select("id");
  if (error || !data || data.length !== 1) {
    if (error) console.error("uygulanabilirlik kaydı başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  return { error: null };
}

export async function activateRevision(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const revisionId = field(formData, "revisionId");
  if (!UUID.test(revisionId)) return { error: FAILED };

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("regulation_revisions")
    .update({ status: "current" })
    .eq("id", revisionId)
    .eq("status", "draft")
    .select("id");
  if (error || !data || data.length !== 1) {
    if (error) console.error("revizyon yürürlüğe alınamadı:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  return { error: null };
}

export async function completeReview(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const revisionId = field(formData, "revisionId");
  if (!UUID.test(revisionId)) return { error: FAILED };

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { error: FAILED };
  const { data, error } = await supabase
    .from("due_items")
    .update({ state: "done" })
    .eq("source_table", "regulation_revisions")
    .eq("source_id", revisionId)
    .eq("owner_id", user.id)
    .eq("state", "open")
    .select("id");
  if (error || !data || data.length === 0) {
    if (error) console.error("gözden geçirme kapatılamadı:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  revalidatePath("/tasks");
  return { error: null };
}

// Uygulanabilirlik önerilerini toplu onaylar: "all" tüm revizyon, kimlik listesi tek bölüm. Karar bekleyen satırlar dışında hiçbir şeye dokunmaz;
// yetki, aal2 ve iş kuralları veritabanında kullanıcının kendi oturumuyla uygulanır.
export async function acceptSuggestions(_prev: AcceptState, formData: FormData): Promise<AcceptState> {
  const revisionId = field(formData, "revisionId");
  const scope = field(formData, "scope");
  if (!UUID.test(revisionId)) return { error: FAILED, accepted: null };

  const supabase = await createClient();
  let result;
  if (scope === "all") {
    result = await supabase.rpc("accept_applicability_suggestions", { p_revision_id: revisionId, p_ref_prefix: null });
  } else {
    let ids: unknown;
    try {
      ids = JSON.parse(field(formData, "ids"));
    } catch {
      return { error: FAILED, accepted: null };
    }
    if (!Array.isArray(ids) || ids.length === 0 || !ids.every((v) => typeof v === "string" && UUID.test(v))) {
      return { error: FAILED, accepted: null };
    }
    result = await supabase.rpc("accept_applicability_suggestions_by_ids", { p_revision_id: revisionId, p_ids: ids });
  }
  if (result.error || typeof result.data !== "number") {
    if (result.error) console.error("öneri onayı başarısız:", result.error.message);
    return { error: userMessage(result.error, FAILED), accepted: null };
  }
  refresh(revisionId);
  return { error: null, accepted: result.data };
}
