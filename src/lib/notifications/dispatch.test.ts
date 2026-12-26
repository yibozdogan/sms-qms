import { describe, it, expect, vi } from "vitest";
import { dispatchNotifications, renderEmail, istanbulToday, MAX_ATTEMPTS, type PendingNotification, type NotificationRepo, type EmailSender } from "@/lib/notifications/dispatch";

const APP = "https://app.test";
const base: PendingNotification = {
  id: 1, reason: "overdue", recipientEmail: "pilot@test.local", recipientName: "Pilot",
  title: "CAP-001 kök neden analizi", dueDate: "2026-12-20",
};

function fakeRepo(items: PendingNotification[]) {
  const marked: number[] = [];
  const failedIds: number[] = [];
  const repo: NotificationRepo = {
    fetchPending: async () => items,
    markSent: async (ids) => { marked.push(...ids); },
    markFailed: async (id) => { failedIds.push(id); },
  };
  return { repo, marked, failedIds };
}

describe("renderEmail", () => {
  it("kayıt biliniyorsa doğrudan kayda, bilinmiyorsa /tasks adresine bağlar", () => {
    const direct = renderEmail({ ...base, sourceTable: "findings", sourceId: "f1", kind: "cap" }, APP);
    expect(direct.text).toContain("https://app.test/bulgular/f1");
    expect(direct.text).not.toContain("/tasks");
    const indirect = renderEmail({ ...base, sourceTable: "provider_approvals", sourceId: "o1", kind: "provider_approval" }, APP);
    expect(indirect.text).toContain("https://app.test/tasks");
  });
  it("nedene göre Türkçe konu üretir", () => {
    expect(renderEmail({ ...base, reason: "due_in_7" }, APP).subject).toBe("Vadesine 7 gün kaldı: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "due_today" }, APP).subject).toBe("Bugün vadesi doluyor: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "overdue" }, APP).subject).toBe("Vadesi geçti: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "escalation" }, APP).subject).toBe("Eskalasyon, ekibinizde vadesi geçen iş: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "level_raised" }, APP).subject).toBe("Bulgu Seviye 1'e yükseldi: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "approval_30" }, APP).subject).toBe("Onayın bitmesine 30 günden az kaldı: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "extension_pending" }, APP).subject).toBe("Ek süre talebi karar bekliyor: CAP-001 kök neden analizi");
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

  it("gönderilemeyeni gönderildi işaretlemez, başarısız denemeyi kaydeder", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    const { repo, marked, failedIds } = fakeRepo([base, { ...base, id: 2, recipientEmail: "ok@test.local" }]);
    const sender: EmailSender = {
      send: async (m) => { if (m.to === "pilot@test.local") throw new Error("smtp"); },
    };
    expect(await dispatchNotifications(repo, sender, { appUrl: APP })).toEqual({ sent: 1, failed: 1, remaining: false });
    expect(marked).toEqual([2]);
    expect(failedIds).toEqual([1]);
    err.mockRestore();
  });

  it("markFailed hatası döngüyü durdurmaz", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    const marked: number[] = [];
    const repo: NotificationRepo = {
      fetchPending: async () => [base, { ...base, id: 2, recipientEmail: "ok@test.local" }],
      markSent: async (ids) => { marked.push(...ids); },
      markFailed: async () => { throw new Error("db"); },
    };
    const sender: EmailSender = { send: async (m) => { if (m.to === "pilot@test.local") throw new Error("smtp"); } };
    expect(await dispatchNotifications(repo, sender, { appUrl: APP })).toEqual({ sent: 1, failed: 1, remaining: false });
    expect(marked).toEqual([2]);
    expect(err.mock.calls.some((c) => String(c[0]).includes("markFailed"))).toBe(true);
    err.mockRestore();
  });

  it("bekleyen yoksa işaretleme çağrısı yapmaz", async () => {
    let called = false;
    const repo: NotificationRepo = { fetchPending: async () => [], markSent: async () => { called = true; }, markFailed: async () => { called = true; } };
    await dispatchNotifications(repo, { send: async () => {} }, { appUrl: APP });
    expect(called).toBe(false);
  });

  it("markSent hatasında failed sayılır ve döngü devam eder", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    const marked: number[] = [];
    const repo: NotificationRepo = {
      fetchPending: async () => [base, { ...base, id: 2 }],
      markSent: async (ids) => { if (ids[0] === 1) throw new Error("db"); marked.push(...ids); },
      markFailed: async () => {},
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
      markFailed: async () => {},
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

  it("depo aynı başarısız satırları döndürmeye devam ederse döngü durur ve aynı satır iki kez denenmez", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    let fetches = 0;
    const attempts: number[] = [];
    const repo: NotificationRepo = {
      fetchPending: async () => { fetches++; return [mk(1), mk(2)]; },
      markSent: async () => {},
      markFailed: async () => { throw new Error("db"); },
    };
    const sender: EmailSender = { send: async () => { attempts.push(1); throw new Error("smtp"); } };
    const r = await dispatchNotifications(repo, sender, { batchSize: 2, appUrl: APP });
    expect(r).toEqual({ sent: 0, failed: 2, remaining: true });
    expect(attempts.length).toBe(2);
    expect(fetches).toBe(2);
    err.mockRestore();
  });

  // Veritabanı davranışını taklit eder: sent_at boş ve attempts < MAX_ATTEMPTS, (attempts, id) sırası.
  function sqlLikeRepo(ids: number[]) {
    const rows = ids.map((id) => ({ n: { ...mk(id), recipientEmail: `u${id}@test.local` }, attempts: 0, sent: false }));
    const failedCalls: number[] = [];
    const repo: NotificationRepo = {
      fetchPending: async (limit) =>
        rows
          .filter((r) => !r.sent && r.attempts < MAX_ATTEMPTS)
          .sort((a, b) => a.attempts - b.attempts || a.n.id - b.n.id)
          .slice(0, limit)
          .map((r) => r.n),
      markSent: async (sentIds) => { rows.forEach((r) => { if (sentIds.includes(r.n.id)) r.sent = true; }); },
      markFailed: async (id) => { failedCalls.push(id); rows.find((r) => r.n.id === id)!.attempts++; },
    };
    return { repo, rows, failedCalls };
  }

  it("kalıcı olarak başarısız dolu bir parti sonraki bildirimleri engellemez", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    const { repo, rows, failedCalls } = sqlLikeRepo([1, 2, 3, 4, 5]);
    const delivered: string[] = [];
    // 1 ve 2 numaralı bildirimlerin alıcı adresi kalıcı olarak geçersiz.
    const sender: EmailSender = {
      send: async (m) => {
        if (m.to === "u1@test.local" || m.to === "u2@test.local") throw new Error("bounce");
        delivered.push(m.to);
      },
    };
    const r = await dispatchNotifications(repo, sender, { batchSize: 2, appUrl: APP });
    // 1 ve 2 bir sonraki çalışmada yeniden denenmek üzere bekler; bu yüzden remaining true.
    expect(r).toEqual({ sent: 3, failed: 2, remaining: true });
    expect(failedCalls).toEqual([1, 2]);
    expect(delivered).toEqual(["u3@test.local", "u4@test.local", "u5@test.local"]);
    expect(rows.filter((x) => x.sent).map((x) => x.n.id)).toEqual([3, 4, 5]);
    err.mockRestore();
  });

  it("deneme sınırına ulaşan bildirim bir daha seçilmez", async () => {
    const err = vi.spyOn(console, "error").mockImplementation(() => {});
    const { repo, rows } = sqlLikeRepo([1]);
    const sender: EmailSender = { send: async () => { throw new Error("bounce"); } };
    for (let run = 0; run < MAX_ATTEMPTS + 2; run++) {
      await dispatchNotifications(repo, sender, { appUrl: APP });
    }
    expect(rows[0].attempts).toBe(MAX_ATTEMPTS);
    expect(await repo.fetchPending(10)).toEqual([]);
    err.mockRestore();
  });
});

describe("istanbulToday", () => {
  it("UTC gece yarısından önce İstanbul'da ertesi gündür", () => {
    expect(istanbulToday(new Date("2026-12-10T21:30:00Z"))).toBe("2026-12-11");
    expect(istanbulToday(new Date("2026-12-10T20:59:00Z"))).toBe("2026-12-10");
  });
});
