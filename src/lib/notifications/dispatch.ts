export type NotificationReason = "due_in_7" | "due_today" | "overdue" | "escalation";

export type PendingNotification = {
  id: number;
  reason: NotificationReason;
  recipientEmail: string;
  recipientName: string;
  title: string;
  dueDate: string; // YYYY-MM-DD
};

export interface NotificationRepo {
  fetchPending(limit: number): Promise<PendingNotification[]>;
  markSent(ids: number[]): Promise<void>;
}

export interface EmailSender {
  send(message: { to: string; subject: string; text: string }): Promise<void>;
}

const SUBJECT_PREFIX: Record<NotificationReason, string> = {
  due_in_7: "Vadesine 7 gün kaldı",
  due_today: "Bugün vadesi doluyor",
  overdue: "Vadesi geçti",
  escalation: "Eskalasyon, ekibinizde vadesi geçen iş",
};

function formatDate(iso: string): string {
  const [y, m, d] = iso.split("-");
  return `${d}.${m}.${y}`;
}

export function renderEmail(n: PendingNotification) {
  const appUrl = process.env.APP_URL ?? "";
  return {
    to: n.recipientEmail,
    subject: `${SUBJECT_PREFIX[n.reason]}: ${n.title}`,
    text: [
      `Sayın ${n.recipientName},`,
      "",
      `"${n.title}" işinin vade tarihi: ${formatDate(n.dueDate)}.`,
      `Görevlerinizi görmek için: ${appUrl}/tasks`,
    ].join("\n"),
  };
}

export async function dispatchNotifications(
  repo: NotificationRepo,
  sender: EmailSender,
  limit = 100,
): Promise<{ sent: number; failed: number }> {
  const pending = await repo.fetchPending(limit);
  const sentIds: number[] = [];
  let failed = 0;
  for (const n of pending) {
    try {
      await sender.send(renderEmail(n));
      sentIds.push(n.id);
    } catch {
      failed++;
    }
  }
  if (sentIds.length > 0) await repo.markSent(sentIds);
  return { sent: sentIds.length, failed };
}
