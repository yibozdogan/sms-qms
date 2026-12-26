import type { SupabaseClient } from "@supabase/supabase-js";
import { MAX_ATTEMPTS, istanbulToday, type NotificationRepo, type PendingNotification, type NotificationReason } from "./dispatch";

type Row = {
  id: number;
  reason: NotificationReason;
  due_items: { title: string; due_date: string; state: string; source_table: string; source_id: string; kind: string } | null;
  profiles: { full_name: string; email: string } | null;
};

export class SupabaseNotificationRepo implements NotificationRepo {
  constructor(private readonly db: SupabaseClient) {}

  async fetchPending(limit: number): Promise<PendingNotification[]> {
    const { data, error } = await this.db
      .from("notifications")
      .select("id, reason, due_items!inner(title, due_date, state, source_table, source_id, kind), profiles!notifications_recipient_id_fkey(full_name, email)")
      .eq("due_items.state", "open")
      .is("sent_at", null)
      .lt("attempts", MAX_ATTEMPTS)
      // Günü geçmiş "7 gün kaldı"/"bugün" hatırlatmaları gönderilmez; gecikme, eskalasyon ve seviye yükselmesi gönderilir.
      .or(`reason.in.(overdue,escalation,level_raised,approval_expired,provider_decision),for_date.gte.${istanbulToday()}`)
      .order("attempts")
      .order("id")
      .limit(limit)
      .returns<Row[]>();
    if (error) throw error;
    return (data ?? [])
      .filter((r) => r.due_items && r.profiles)
      .map((r) => ({
        id: r.id,
        reason: r.reason,
        title: r.due_items!.title,
        dueDate: r.due_items!.due_date,
        sourceTable: r.due_items!.source_table,
        sourceId: r.due_items!.source_id,
        kind: r.due_items!.kind,
        recipientEmail: r.profiles!.email,
        recipientName: r.profiles!.full_name,
      }));
  }

  async markSent(ids: number[]): Promise<void> {
    const { error } = await this.db.rpc("mark_notifications_sent", { ids });
    if (error) throw error;
  }

  async markFailed(id: number, err: string): Promise<void> {
    const { error } = await this.db.rpc("mark_notification_failed", { id, err });
    if (error) throw error;
  }
}
