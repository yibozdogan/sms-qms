import { describe, it, expect, vi } from "vitest";
import { dispatchNotifications, renderEmail, type PendingNotification, type NotificationRepo, type EmailSender } from "@/lib/notifications/dispatch";

const APP = "https://app.test";
const base: PendingNotification = {
  id: 1, reason: "overdue", recipientEmail: "pilot@test.local", recipientName: "Pilot",
  title: "CAP-001 kök neden analizi", dueDate: "2026-12-20",
};

function fakeRepo(items: PendingNotification[]) {
  const marked: number[] = [];
  const repo: NotificationRepo = {
    fetchPending: async () => items,
    markSent: async (ids) => { marked.push(...ids); },
  };
  return { repo, marked };
}

describe("renderEmail", () => {
  it("nedene göre Türkçe konu üretir", () => {
    expect(renderEmail({ ...base, reason: "due_in_7" }, APP).subject).toBe("Vadesine 7 gün kaldı: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "due_today" }, APP).subject).toBe("Bugün vadesi doluyor: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "overdue" }, APP).subject).toBe("Vadesi geçti: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "escalation" }, APP).subject).toBe("Eskalasyon, ekibinizde vadesi geçen iş: CAP-001 kök neden analizi");
  });

  it("alıcıyı ve vade tarihini içerir", () => {
    const mail = renderEmail(base, APP);
    expect(mail.to).toBe("pilot@test.local");
    expect(mail.text).toContain("20.12.2026");
    expect(mail.text).toContain("https://app.test/tasks");
  });
});

describe("dispatchNotifications", () => {
  it("gönderilenleri işaretler", async () => {
    const { repo, marked } = fakeRepo([base, { ...base, id: 2 }]);
    const sent: string[] = [];
    const sender: EmailSender = { send: async (m) => { sent.push(m.to); } };
    expect(await dispatchNotifications(repo, sender, { appUrl: APP })).toEqual({ sent: 2, failed: 0, remaining: false });
    expect(marked).toEqual([1, 2]);
  });

  it("gönderilemeyeni işaretlemez, sonraki çalışmada tekrar denenir", async () => {
    const { repo, marked } = fakeRepo([base, { ...base, id: 2, recipientEmail: "ok@test.local" }]);
    const sender: EmailSender = {
      send: async (m) => { if (m.to === "pilot@test.local") throw new Error("smtp"); },
    };
    expect(await dispatchNotifications(repo, sender, { appUrl: APP })).toEqual({ sent: 1, failed: 1, remaining: false });
    expect(marked).toEqual([2]);
  });

  it("bekleyen yoksa işaretleme çağrısı yapmaz", async () => {
    let called = false;
    const repo: NotificationRepo = { fetchPending: async () => [], markSent: async () => { called = true; } };
    await dispatchNotifications(repo, { send: async () => {} }, { appUrl: APP });
    expect(called).toBe(false);
  });

  it("markSent hatasında failed sayılır ve döngü devam eder", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    const marked: number[] = [];
    const repo: NotificationRepo = {
      fetchPending: async () => [base, { ...base, id: 2 }],
      markSent: async (ids) => { if (ids[0] === 1) throw new Error("db"); marked.push(...ids); },
    };
    const sent: number[] = [];
    const sender: EmailSender = { send: async () => { sent.push(1); } };
    expect(await dispatchNotifications(repo, sender, { appUrl: APP })).toEqual({ sent: 1, failed: 1, remaining: false });
    expect(sent.length).toBe(2);
    expect(marked).toEqual([2]);
    expect(err).toHaveBeenCalled();
    err.mockRestore();
  });

  function queueRepo(batches: PendingNotification[][]) {
    const marked: number[] = [];
    let i = 0;
    const repo: NotificationRepo = {
      fetchPending: async () => batches[i++] ?? [],
      markSent: async (ids) => { marked.push(...ids); },
    };
    return { repo, marked };
  }
  const mk = (id: number): PendingNotification => ({ ...base, id });

  it("birikmiş işleri partiler halinde bitirir", async () => {
    const { repo, marked } = queueRepo([[mk(1), mk(2)], [mk(3), mk(4)], [mk(5)]]);
    const r = await dispatchNotifications(repo, { send: async () => {} }, { batchSize: 2, appUrl: APP });
    expect(r).toEqual({ sent: 5, failed: 0, remaining: false });
    expect(marked).toEqual([1, 2, 3, 4, 5]);
  });

  it("maxBatches sınırında remaining true döner", async () => {
    const { repo } = queueRepo([[mk(1), mk(2)], [mk(3), mk(4)], [mk(5), mk(6)]]);
    const r = await dispatchNotifications(repo, { send: async () => {} }, { batchSize: 2, maxBatches: 2, appUrl: APP });
    expect(r).toEqual({ sent: 4, failed: 0, remaining: true });
  });

  it("dolu partide hepsi başarısızsa döngü durur", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    let fetches = 0;
    const repo: NotificationRepo = {
      fetchPending: async () => { fetches++; return [mk(1), mk(2)]; },
      markSent: async () => {},
    };
    const sender: EmailSender = { send: async () => { throw new Error("smtp"); } };
    const r = await dispatchNotifications(repo, sender, { batchSize: 2, appUrl: APP });
    expect(r).toEqual({ sent: 0, failed: 2, remaining: true });
    expect(fetches).toBe(1);
    err.mockRestore();
  });
});
