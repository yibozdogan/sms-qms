import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { ActionForm } from "../action-form";
import { enableEscalation } from "../actions";

type Row = { id: string; number: string; title: string; owner_id: string; due_date: string };

async function EscalationContent() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: isDirector }, { data: settings, error }, { data: rows, error: rowsError }, { data: people }] = await Promise.all([
    supabase.rpc("has_role", { r: "compliance_manager" }),
    supabase.from("finding_rule_settings").select("escalation_enabled_at, escalation_enabled_by").maybeSingle(),
    supabase.from("findings_to_escalate").select("id, number, title, owner_id, due_date").order("due_date").order("number").returns<Row[]>(),
    supabase.from("profiles").select("id, full_name"),
  ]);
  if (!isDirector) notFound();
  if (error || rowsError || !settings) {
    console.error("yükseltme kuralı sorgusu başarısız:", (error ?? rowsError)?.message);
    return <p className="text-red-700">Sayfa yüklenemedi, lütfen yenileyin.</p>;
  }
  const name = (id: string | null) => (people ?? []).find((p) => p.id === id)?.full_name ?? "-";

  if (settings.escalation_enabled_at) {
    const day = new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(settings.escalation_enabled_at));
    return <p>Yükseltme {day} tarihinde {name(settings.escalation_enabled_by)} tarafından açıldı. Süresi geçen Seviye 2 bulgular ertesi gün Seviye 1&apos;e yükselir; otorite ve tedarikçi denetimi bulguları yükselmez.</p>;
  }

  const list = rows ?? [];
  return (
    <>
      <p className="mb-4">
        Kural açıldığında aşağıdaki {list.length} bulgu hemen Seviye 1&apos;e yükselir ve sorumlu müdüre bildirilir. Yeni süre verilmez ve
        işlem geri alınamaz. Sonrasında süresi geçen her Seviye 2 bulgu ertesi gün yükselir. Otorite ve
        tedarikçi denetimi bulguları yükselmez.
      </p>
      {list.length === 0 ? (
        <p className="mb-4 text-slate-500">Şu anda süresi geçmiş Seviye 2 bulgu yok.</p>
      ) : (
        <table className="mb-6 w-full text-left text-sm">
          <thead><tr className="border-b"><th className="py-2">No</th><th>Bulgu</th><th>Sorumlu</th><th>Vade</th></tr></thead>
          <tbody>
            {list.map((r) => (
              <tr key={r.id} className="border-b align-top">
                <td className="whitespace-nowrap py-2"><Link href={`/bulgular/${r.id}`} className="font-medium hover:underline">{r.number}</Link></td>
                <td className="py-2">{r.title}</td>
                <td className="py-2">{name(r.owner_id)}</td>
                <td className="whitespace-nowrap py-2">{formatDate(r.due_date)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <ActionForm action={enableEscalation}>
        {list.map((r) => <input key={r.id} type="hidden" name="reviewed" value={r.id} />)}
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" name="confirm" required /> Listeyi inceledim; kural açılsın
        </label>
        <button type="submit" className="rounded bg-slate-900 px-3 py-1 text-white">Yükseltmeyi aç</button>
      </ActionForm>
    </>
  );
}

export default function EscalationPage() {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <p className="mb-4 text-sm"><Link href="/bulgular" className="hover:underline">← Bulgular</Link></p>
      <h1 className="mb-6 text-2xl font-semibold">Süresi geçen Seviye 2 bulgular</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <EscalationContent />
      </Suspense>
    </main>
  );
}
