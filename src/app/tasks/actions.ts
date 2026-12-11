"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";

export type CompleteState = { error: string | null };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FAILED = "Görev tamamlanamadı. Lütfen sayfayı yenileyip tekrar deneyin.";

// Kullanıcının kendi oturumuyla çalışır: RLS, aal2 ve sahip korumaları veritabanında uygulanır.
export async function completeDueItem(_prev: CompleteState, formData: FormData): Promise<CompleteState> {
  const id = formData.get("id");
  if (typeof id !== "string" || !UUID.test(id)) return { error: FAILED };

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { error: FAILED };
  const { data, error } = await supabase
    .from("due_items")
    .update({ state: "done" })
    .eq("id", id)
    .eq("owner_id", user.id)
    .eq("state", "open")
    .select("id");

  if (error || !data || data.length !== 1) {
    if (error) console.error("due_items tamamlama başarısız:", error.message);
    return { error: FAILED };
  }
  revalidatePath("/tasks");
  return { error: null };
}
