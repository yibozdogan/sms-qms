import type { SupabaseClient } from "@supabase/supabase-js";

type Row = { auditor_id: string; auditor: { full_name: string; active: boolean } | null };

/** Sahada yetkili etkin denetçiler; sahanın kendi direktörü denetleyemez. */
export async function auditorsFor(supabase: SupabaseClient, areaCode: string, managerId: string): Promise<[string, string][]> {
  const { data, error } = await supabase.from("auditor_authorizations")
    .select("auditor_id, auditor:profiles!auditor_authorizations_auditor_id_fkey(full_name, active), area:audit_areas!inner(code)")
    .eq("active", true).eq("area.code", areaCode).returns<Row[]>();
  if (error) console.error("denetçi sorgusu başarısız:", error.message);
  return (data ?? []).filter((r) => r.auditor?.active && r.auditor_id !== managerId).map((r) => [r.auditor_id, r.auditor!.full_name]);
}
