import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { GUARDED, closableByHand, resolveTargets, taskHref, type Task } from "@/lib/tasks/link";
import { CompleteButton } from "./complete-button";

const STATUS_LABEL: Record<string, string> = {
  overdue: "Gecikmiş",
  due_today: "Bugün",
  due_soon: "7 gün içinde",
  on_track: "Zamanında",
};
const STATUS_CLASS: Record<string, string> = {
  overdue: "bg-red-100 text-red-800",
  due_today: "bg-orange-100 text-orange-800",
  due_soon: "bg-yellow-100 text-yellow-800",
  on_track: "bg-green-100 text-green-800",
};
const ORDER = ["overdue", "due_today", "due_soon", "on_track"];

type Item = Task & { id: string; title: string; due_date: string; status: string };

// Okuma onayı: read_ack veya sağlayıcı hizmetine bağlı "okuyun"/"bilginize" işi.
const isReadAck = (i: Item) => i.kind === "read_ack" || (i.source_table === "provider_services" && /(okuyun|bilginize):/.test(i.title));

async function TasksContent() {
  // Supabase oturum kontrolü Date.now() kullanır; içeriği istek anında üretmek için önce io() beklenir.
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: items, error: itemsError }, { data: counts, error: countsError }] = await Promise.all([
    supabase
      .from("due_items_status")
      .select("id, title, kind, due_date, status, source_table, source_id")
      .eq("owner_id", user.id)
      .eq("state", "open")
      .order("due_date")
      .returns<Item[]>(),
    supabase.rpc("my_due_counts"),
  ]);

  if (itemsError || countsError) {
    if (itemsError) console.error("due_items_status sorgusu başarısız:", itemsError.message);
    if (countsError) console.error("my_due_counts çağrısı başarısız:", countsError.message);
    return <p className="text-red-700">Görevler yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }

  const targets = await resolveTargets(supabase, items ?? []);
  const countRows = (counts ?? []) as { status: string; n: number | string }[];
  const countOf = (s: string) => Number(countRows.find((c) => c.status === s)?.n ?? 0);

  return (
    <>
      <div className="mb-8 grid grid-cols-2 gap-4 md:grid-cols-4">
        {ORDER.map((s) => (
          <div key={s} className={`rounded p-4 ${STATUS_CLASS[s]}`}>
            <div className="text-sm">{STATUS_LABEL[s]}</div>
            <div className="text-3xl font-bold">{countOf(s)}</div>
          </div>
        ))}
      </div>
      {items && items.length > 0 ? (
        <table className="w-full text-left text-sm">
          <thead>
            <tr className="border-b"><th className="py-2">İş</th><th>Vade</th><th>Durum</th><th></th></tr>
          </thead>
          <tbody>
            {items.map((i) => {
              const href = taskHref(i, targets.get(i.source_id ?? ""));
              return (
              <tr key={i.id} className="border-b">
                <td className="py-2">{href ? <Link href={href} className="underline">{i.title}</Link> : i.title}</td>
                <td>{formatDate(i.due_date)}</td>
                <td><span className={`rounded px-2 py-1 ${STATUS_CLASS[i.status]}`}>{STATUS_LABEL[i.status] ?? i.status}</span></td>
                <td className="py-2">
                  {closableByHand(i) ? (
                    <CompleteButton id={i.id} label={isReadAck(i) ? "Okudum" : "Tamamlandı"} />
                  ) : href && GUARDED.has(i.source_table) ? (
                    <Link href={href} className="underline">{i.source_table === "provider_findings" && i.kind === "action" ? "Teslimi kaydet" : "Aç"}</Link>
                  ) : null}
                </td>
              </tr>
              );
            })}
          </tbody>
        </table>
      ) : (
        <p className="text-slate-500">Açık göreviniz yok.</p>
      )}
    </>
  );
}

export default function TasksPage() {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Görevlerim</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <TasksContent />
      </Suspense>
    </main>
  );
}
