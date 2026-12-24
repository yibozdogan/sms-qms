import { describe, it, expect, vi, afterEach } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import { SupabaseNotificationRepo } from "@/lib/notifications/supabase-repo";
import { MAX_ATTEMPTS } from "@/lib/notifications/dispatch";

type Call = [string, ...unknown[]];

function fakeDb(result: { data: unknown; error: unknown } = { data: [], error: null }) {
  const calls: Call[] = [];
  const builder: Record<string, unknown> = {};
  for (const m of ["from", "select", "eq", "is", "lt", "or", "order", "limit"]) {
    builder[m] = (...args: unknown[]) => { calls.push([m, ...args]); return builder; };
  }
  builder.returns = () => Promise.resolve(result);
  const rpcCalls: Call[] = [];
  const db = {
    from: (t: string) => { calls.push(["from", t]); return builder; },
    rpc: async (fn: string, args: unknown) => { rpcCalls.push([fn, args]); return { error: null }; },
  } as unknown as SupabaseClient;
  return { db, calls, rpcCalls };
}

afterEach(() => { vi.useRealTimers(); });

describe("SupabaseNotificationRepo.fetchPending", () => {
  it("gönderilmemiş, deneme sınırı altındaki satırları (attempts, id) sırasıyla ister", async () => {
    const { db, calls } = fakeDb();
    await new SupabaseNotificationRepo(db).fetchPending(50);
    expect(calls).toContainEqual(["eq", "due_items.state", "open"]);
    expect(calls).toContainEqual(["is", "sent_at", null]);
    expect(calls).toContainEqual(["lt", "attempts", MAX_ATTEMPTS]);
    const orders = calls.filter((c) => c[0] === "order").map((c) => c[1]);
    expect(orders).toEqual(["attempts", "id"]);
    expect(calls).toContainEqual(["limit", 50]);
  });

  it("günü geçmiş 7 gün/bugün hatırlatmalarını İstanbul gününe göre dışlar", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-10T22:00:00Z")); // İstanbul'da 11.12.2026 01:00
    const { db, calls } = fakeDb();
    await new SupabaseNotificationRepo(db).fetchPending(10);
    expect(calls).toContainEqual(["or", "reason.in.(overdue,escalation,level_raised,approval_expired,provider_decision),for_date.gte.2026-12-11"]);
  });

  it("satırları PendingNotification biçimine çevirir", async () => {
    const { db } = fakeDb({
      data: [{ id: 7, reason: "overdue", due_items: { title: "CAP", due_date: "2026-12-01", state: "open" }, profiles: { full_name: "Pilot", email: "p@test.local" } }],
      error: null,
    });
    expect(await new SupabaseNotificationRepo(db).fetchPending(10)).toEqual([
      { id: 7, reason: "overdue", title: "CAP", dueDate: "2026-12-01", recipientEmail: "p@test.local", recipientName: "Pilot" },
    ]);
  });
});

describe("SupabaseNotificationRepo.markFailed", () => {
  it("mark_notification_failed RPC'sini id ve hata ile çağırır", async () => {
    const { db, rpcCalls } = fakeDb();
    await new SupabaseNotificationRepo(db).markFailed(3, "bounce");
    expect(rpcCalls).toEqual([["mark_notification_failed", { id: 3, err: "bounce" }]]);
  });
});
