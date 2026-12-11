import type { SupabaseClient } from "@supabase/supabase-js";
import type { NotificationRepo, PendingNotification, NotificationReason } from "./dispatch";

type Row = {
  id: number;
  reason: NotificationReason;
  due_items: { title: string; due_date: string } | null;
  profiles: { full_name: string; email: string } | null;
};

export class SupabaseNotificationRepo implements NotificationRepo {
  constructor(private readonly db: SupabaseClient) {}

  async fetchPending(limit: number): Promise<PendingNotification[]> {
    const { data, error } = await this.db
      .from("notifications")
      .select("id, reason, due_items(title, due_date), profiles!notifications_recipient_id_fkey(full_name, email)")
      .is("sent_at", null)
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
        recipientEmail: r.profiles!.email,
        recipientName: r.profiles!.full_name,
      }));
  }

  async markSent(ids: number[]): Promise<void> {
    const { error } = await this.db.rpc("mark_notifications_sent", { ids });
    if (error) throw error;
  }
}
