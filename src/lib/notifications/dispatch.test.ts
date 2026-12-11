import { describe, it, expect } from "vitest";
import { dispatchNotifications, renderEmail, type PendingNotification, type NotificationRepo, type EmailSender } from "@/lib/notifications/dispatch";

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
    expect(renderEmail({ ...base, reason: "due_in_7" }).subject).toBe("Vadesine 7 gün kaldı: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "due_today" }).subject).toBe("Bugün vadesi doluyor: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "overdue" }).subject).toBe("Vadesi geçti: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "escalation" }).subject).toBe("Eskalasyon, ekibinizde vadesi geçen iş: CAP-001 kök neden analizi");
  });

  it("alıcıyı ve vade tarihini içerir", () => {
    const mail = renderEmail(base);
    expect(mail.to).toBe("pilot@test.local");
    expect(mail.text).toContain("20.12.2026");
  });
});

describe("dispatchNotifications", () => {
  it("gönderilenleri işaretler", async () => {
    const { repo, marked } = fakeRepo([base, { ...base, id: 2 }]);
    const sent: string[] = [];
    const sender: EmailSender = { send: async (m) => { sent.push(m.to); } };
    expect(await dispatchNotifications(repo, sender)).toEqual({ sent: 2, failed: 0 });
    expect(marked).toEqual([1, 2]);
  });

  it("gönderilemeyeni işaretlemez, sonraki çalışmada tekrar denenir", async () => {
    const { repo, marked } = fakeRepo([base, { ...base, id: 2, recipientEmail: "ok@test.local" }]);
    const sender: EmailSender = {
      send: async (m) => { if (m.to === "pilot@test.local") throw new Error("smtp"); },
    };
    expect(await dispatchNotifications(repo, sender)).toEqual({ sent: 1, failed: 1 });
    expect(marked).toEqual([2]);
  });

  it("bekleyen yoksa işaretleme çağrısı yapmaz", async () => {
    let called = false;
    const repo: NotificationRepo = { fetchPending: async () => [], markSent: async () => { called = true; } };
    await dispatchNotifications(repo, { send: async () => {} });
    expect(called).toBe(false);
  });
});
