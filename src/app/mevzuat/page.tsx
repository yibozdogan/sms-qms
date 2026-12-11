import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { PHASE_LABEL, STATUS_LABEL, type Phase, type RevisionStatus } from "@/lib/regulations/labels";

type Row = {
  revision_id: string;
  authority_code: string;
  code: string;
  title: string;
  phase: Phase;
  label: string;
  status: RevisionStatus;
  effective_on: string;
  total: number;
  ai_pending: number;
  review_open: number;
  accepted: number;
  applicable: number;
  applicability_open: number;
};

async function LibraryContent() {
  // Supabase oturum kontrolü Date.now() kullanır; içerik istek anında üretilir.
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const { data, error } = await supabase
    .from("regulation_revision_stats")
    .select("revision_id, authority_code, code, title, phase, label, status, effective_on, total, ai_pending, review_open, accepted, applicable, applicability_open")
    .neq("status", "superseded")
    .order("code")
    .order("label")
    .returns<Row[]>();

  if (error) {
    console.error("regulation_revision_stats sorgusu başarısız:", error.message);
    return <p className="text-red-700">Mevzuat listesi yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }
  if (!data || data.length === 0) return <p className="text-slate-500">Henüz mevzuat yüklenmedi.</p>;

  return (
    <table className="w-full text-left text-sm">
      <thead>
        <tr className="border-b">
          <th className="py-2">Mevzuat</th><th>Faz</th><th>Revizyon</th><th>Yürürlük</th>
          <th className="text-right">Madde</th><th className="text-right">Ajan bekliyor</th>
          <th className="text-right">İnceleme bekliyor</th><th className="text-right">Kabul</th>
          <th className="text-right">Uygulanır</th><th className="text-right">Karar bekliyor</th>
        </tr>
      </thead>
      <tbody>
        {data.map((r) => (
          <tr key={r.revision_id} className="border-b">
            <td className="py-2">
              <Link href={`/mevzuat/${r.revision_id}`} className="font-medium hover:underline">{r.code}</Link>
              <div className="text-xs text-slate-600">{r.authority_code} · {r.title}</div>
            </td>
            <td>{PHASE_LABEL[r.phase]}</td>
            <td>{r.label} <span className="text-xs text-slate-600">({STATUS_LABEL[r.status]})</span></td>
            <td>{formatDate(r.effective_on)}</td>
            <td className="text-right">{r.total}</td>
            <td className="text-right">{r.ai_pending}</td>
            <td className="text-right">{r.review_open}</td>
            <td className="text-right">{r.accepted}</td>
            <td className="text-right">{r.applicable}</td>
            <td className="text-right">{r.applicability_open}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

export default function MevzuatPage() {
  return (
    <main className="mx-auto max-w-5xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Mevzuat</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <LibraryContent />
      </Suspense>
    </main>
  );
}
