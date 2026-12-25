import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";

// Modülün sunucu işlemlerinin ortak parçaları. Bu dosyada "use server" yoktur: buradakiler tarayıcıdan çağrılamaz.
export type ActionState = { error: string | null; ok?: boolean };

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const DATE = /^\d{4}-\d{2}-\d{2}$/;
export const FAILED = "İşlem kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";

export function text(form: FormData, key: string): string {
  const v = form.get(key);
  return typeof v === "string" ? v.trim() : "";
}
export const pick = <K extends string>(form: FormData, ...keys: K[]) => Object.fromEntries(keys.map((k) => [k, text(form, k)])) as Record<K, string>;
export const yesNo = (v: string): boolean | null => (v === "evet" ? true : v === "hayir" ? false : null);

// Bütün işlemler kullanıcının kendi oturumuyla çalışır; yetki ve kurallar veritabanı fonksiyonlarında zorlanır.
export async function call(fn: string, args: Record<string, unknown>): Promise<ActionState & { data?: unknown }> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc(fn, args);
  if (error) {
    console.error(`${fn} başarısız:`, error.message);
    return { error: userMessage(error, FAILED) };
  }
  for (const path of ["/saglayicilar", "/denetim", "/bulgular"]) revalidatePath(path, "layout");
  revalidatePath("/tasks");
  return { error: null, ok: true, data };
}

/** Formdaki kayıt numarasını denetler, işlemi çağırır, sonucu ekrana uygun döndürür. */
export async function onRecord(form: FormData, field: string, param: string, fn: string, args: Record<string, unknown>): Promise<ActionState> {
  const id = text(form, field);
  if (!UUID.test(id)) return { error: FAILED };
  const { error, ok } = await call(fn, { [param]: id, ...args });
  return { error, ok };
}
export const onService = (form: FormData, fn: string, args: Record<string, unknown>) => onRecord(form, "service_id", "p_service", fn, args);
export const onAudit = (form: FormData, fn: string, args: Record<string, unknown>) => onRecord(form, "audit_id", "p_audit", fn, args);
