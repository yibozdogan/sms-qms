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

export function renderEmail(n: PendingNotification, appUrl: string) {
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

function errMessage(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}

export async function dispatchNotifications(
  repo: NotificationRepo,
  sender: EmailSender,
  options: { batchSize?: number; maxBatches?: number; appUrl?: string } = {},
): Promise<{ sent: number; failed: number; remaining: boolean }> {
  const { batchSize = 100, maxBatches = 10, appUrl = "" } = options;
  let sent = 0;
  let failed = 0;
  let remaining = false;
  for (let b = 0; b < maxBatches; b++) {
    const pending = await repo.fetchPending(batchSize);
    let batchSent = 0;
    for (const n of pending) {
      try {
        await sender.send(renderEmail(n, appUrl));
      } catch (e) {
        failed++;
        console.error(`notification ${n.id} send failed: ${errMessage(e)}`);
        continue;
      }
      try {
        await repo.markSent([n.id]);
        batchSent++;
      } catch (e) {
        failed++;
        console.error(`notification ${n.id} markSent failed: ${errMessage(e)}`);
      }
    }
    sent += batchSent;
    remaining = pending.length >= batchSize;
    if (!remaining || batchSent === 0) break;
  }
  return { sent, failed, remaining };
}
