"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { userMessage } from "@/lib/db-error";
import { loadDecisions } from "@/lib/compliance/load";
import { decisionsByDocument, planDecisions, type DbRequirement } from "@/lib/compliance/decisions";

export type ApplyState = {
  error: string | null;
  result: { accepted: number; overridden: number; conflicts: number; failed: number } | null;
};

const FAILED = "Kararlar kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";

// Onaylanmış baseline'daki uygulanabilirlik kararlarını kullanıcının kendi oturumuyla yazar; karar sahibi ve zamanı
// veritabanında o kullanıcı olarak kaydedilir. Yalnız "karar bekliyor" maddeler değişir, çelişkili maddeler beklemede kalır.
export async function applyBaselineDecisions(_prev: ApplyState, formData: FormData): Promise<ApplyState> {
  if (formData.get("confirm") !== "evet") return { error: "Onay kutusunu işaretleyin.", result: null };
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { error: FAILED, result: null };
  const editor = await supabase.rpc("is_library_editor");
  if (editor.error || editor.data !== true) return { error: "Bu işlem için kütüphane düzenleme yetkisi gerekir.", result: null };

  const byDoc = decisionsByDocument(await loadDecisions());
  const { data: revs, error: revErr } = await supabase
    .from("regulation_revision_stats")
    .select("revision_id, code, status")
    .neq("status", "superseded")
    .returns<{ revision_id: string; code: string; status: string }[]>();
  if (revErr || !revs) {
    if (revErr) console.error("revizyon listesi alınamadı:", revErr.message);
    return { error: userMessage(revErr, FAILED), result: null };
  }

  const result = { accepted: 0, overridden: 0, conflicts: 0, failed: 0 };
  for (const rev of revs) {
    const decisions = byDoc.get(rev.code);
    if (!decisions) continue;
    let rows: DbRequirement[];
    try {
      rows = await fetchAll<DbRequirement>((from, to) =>
        supabase
          .from("requirements")
          .select("id, ref, applicability, applicability_suggestion, applicability_suggestion_note, verification")
          .eq("revision_id", rev.revision_id)
          .eq("applicability", "undetermined")
          .order("sort_order")
          .order("id")
          .range(from, to),
      );
    } catch (e) {
      console.error("maddeler alınamadı:", (e as Error).message);
      return { error: FAILED, result };
    }
    const plan = planDecisions(rows, decisions);
    result.conflicts += plan.conflicts.length;

    for (let i = 0; i < plan.acceptIds.length; i += 500) {
      const ids = plan.acceptIds.slice(i, i + 500);
      const { data, error } = await supabase.rpc("accept_applicability_suggestions_by_ids", { p_revision_id: rev.revision_id, p_ids: ids });
      if (error || typeof data !== "number") {
        if (error) console.error("toplu onay başarısız:", error.message);
        result.failed += ids.length;
      } else {
        result.accepted += data;
      }
    }
    for (const o of plan.overrides) {
      const { data, error } = await supabase
        .from("requirements")
        .update({ applicability: o.applicability, applicability_note: o.note })
        .eq("id", o.id)
        .eq("revision_id", rev.revision_id)
        .eq("applicability", "undetermined")
        .select("id");
      if (error || !data || data.length !== 1) {
        if (error) console.error("karar kaydı başarısız:", error.message);
        result.failed += 1;
      } else {
        result.overridden += 1;
      }
    }
    revalidatePath(`/mevzuat/${rev.revision_id}`);
  }
  revalidatePath("/mevzuat");
  revalidatePath("/uyum");
  return { error: result.failed > 0 ? `${result.failed} madde kaydedilemedi; tekrar denerseniz yalnız kalanlar işlenir.` : null, result };
}
