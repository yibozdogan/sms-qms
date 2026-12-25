import type { SupabaseClient } from "@supabase/supabase-js";
import type { DueStatus, EffectivenessResult, FindingFilters, Level, Status } from "./labels";

export type FindingRow = {
  id: string; number: string; title: string; description: string; level: Level; status: Status; due_status: DueStatus;
  due_date: string | null; original_due_date: string | null; notified_at: string; closed_at: string | null; source: string;
  area_code: string; owner_name: string; regulation_code: string | null; requirement_ref: string | null;
  repeat_of_number: string | null; extended: boolean; audit_number: string | null;
  escalated_at: string | null; effectiveness_due_on: string | null; effectiveness_result: EffectivenessResult | null; follow_up_number: string | null;
  provider_name: string | null; awaiting_delivery: boolean;
};

export const FINDING_COLUMNS =
  "id, number, title, description, level, status, due_status, due_date, original_due_date, notified_at, closed_at, source, area_code, owner_name, regulation_code, requirement_ref, repeat_of_number, extended, audit_number, escalated_at, effectiveness_due_on, effectiveness_result, follow_up_number, provider_name, awaiting_delivery";

/**
 * Liste, pano kartları ve dışa aktarım aynı sorguyu kullanır (spec sabit kural 4).
 * Vade süzgeci kartların sayısını bozmamak için burada değil, çağıranda uygulanır.
 */
export function findingsQuery(supabase: SupabaseClient, f: FindingFilters) {
  let q = supabase.from("findings_status").select(FINDING_COLUMNS);
  if (f.durum === "acik_tumu") q = q.neq("status", "kapandi");
  else if (f.durum) q = q.eq("status", f.durum);
  if (f.seviye) q = q.eq("level", f.seviye);
  if (f.saha) q = q.eq("area_code", f.saha);
  if (f.kaynak) q = q.eq("source", f.kaynak);
  if (f.mevzuat) q = q.eq("regulation_code", f.mevzuat);
  if (f.madde) q = q.eq("requirement_ref", f.madde);
  return q.order("due_date", { nullsFirst: false }).order("number").returns<FindingRow[]>();
}
