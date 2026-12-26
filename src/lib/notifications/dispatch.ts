import { taskHref } from "../tasks/link";

export type NotificationReason = "due_in_7" | "due_today" | "overdue" | "escalation" | "level_raised" | "extension_pending"
  | "approval_90" | "approval_60" | "approval_30" | "approval_expired" | "provider_decision";

export type PendingNotification = {
  id: number;
  reason: NotificationReason;
  recipientEmail: string;
  recipientName: string;
  title: string;
  dueDate: string; // YYYY-MM-DD
  sourceTable?: string;
  sourceId?: string;
  kind?: string;
};

export interface NotificationRepo {
  /**
   * Gönderilmemiş ve deneme sınırını (MAX_ATTEMPTS) aşmamış bildirimler, (attempts, id) sırasıyla.
   * Günü geçmiş hatırlatmalar (due_in_7, due_today ve for_date < bugün) dahil edilmez.
   */
  fetchPending(limit: number): Promise<PendingNotification[]>;
  markSent(ids: number[]): Promise<void>;
  /** Denemeyi artırır, hatayı kaydeder; böylece kalıcı hatalar kuyruğun sonuna düşer. */
  markFailed(id: number, error: string): Promise<void>;
}

export const MAX_ATTEMPTS = 5;

/** Europe/Istanbul takvim günü, YYYY-MM-DD. */
export function istanbulToday(now: Date = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul", year: "numeric", month: "2-digit", day: "2-digit" }).format(now);
}

export interface EmailSender {
  send(message: { to: string; subject: string; text: string }): Promise<void>;
}

const SUBJECT_PREFIX: Record<NotificationReason, string> = {
  due_in_7: "Vadesine 7 gün kaldı",
  due_today: "Bugün vadesi doluyor",
  overdue: "Vadesi geçti",
  escalation: "Eskalasyon, ekibinizde vadesi geçen iş",
  level_raised: "Bulgu Seviye 1'e yükseldi",
  extension_pending: "Ek süre talebi karar bekliyor",
  approval_90: "Onayın bitmesine 90 günden az kaldı",
  approval_60: "Onayın bitmesine 60 günden az kaldı",
  approval_30: "Onayın bitmesine 30 günden az kaldı",
  approval_expired: "Onayın süresi doldu, 10 iş günü içinde güncel belge gerekiyor",
  provider_decision: "Hizmet sağlayıcı kararı",
};

function formatDate(iso: string): string {
  const [y, m, d] = iso.split("-");
  return `${d}.${m}.${y}`;
}

export function renderEmail(n: PendingNotification, appUrl: string) {
  const href = taskHref({ source_table: n.sourceTable ?? "", source_id: n.sourceId ?? null, kind: n.kind ?? "" });
  return {
    to: n.recipientEmail,
    subject: `${SUBJECT_PREFIX[n.reason]}: ${n.title}`,
    text: [
      `Sayın ${n.recipientName},`,
      "",
      `"${n.title}" işinin vade tarihi: ${formatDate(n.dueDate)}.`,
      href ? `Kaydı açmak için: ${appUrl}${href}` : `Görevlerinizi görmek için: ${appUrl}/tasks`,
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
  // Bir çalışmada aynı bildirim iki kez denenmez (markFailed/markSent başarısız olsa bile).
  const seen = new Set<number>();
  for (let b = 0; b < maxBatches; b++) {
    const pending = await repo.fetchPending(batchSize);
    remaining = pending.length >= batchSize;
    const fresh = pending.filter((n) => !seen.has(n.id));
    if (fresh.length === 0) break;
    for (const n of fresh) {
      seen.add(n.id);
      try {
        await sender.send(renderEmail(n, appUrl));
      } catch (e) {
        failed++;
        const message = errMessage(e);
        console.error(`notification ${n.id} send failed: ${message}`);
        try {
          await repo.markFailed(n.id, message);
        } catch (e2) {
          console.error(`notification ${n.id} markFailed failed: ${errMessage(e2)}`);
        }
        continue;
      }
      try {
        await repo.markSent([n.id]);
        sent++;
      } catch (e) {
        failed++;
        console.error(`notification ${n.id} markSent failed: ${errMessage(e)}`);
      }
    }
    if (!remaining) break;
  }
  return { sent, failed, remaining };
}
