import { Suspense } from "react";
import Link from "next/link";
import { notFound } from "next/navigation";
import { PrintButton } from "@/app/denetim/[id]/rapor/print-button";
import { LEVEL_LABEL, type Level } from "@/lib/findings/labels";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { OPERATION_DECISION_LABEL, statusLabel, type ProviderStatus } from "@/lib/providers/labels";
import { istanbulDay, overdueIn, quarterOf, shiftQuarter } from "@/lib/providers/quarter";
import { requireFull } from "../session";

type Finding = { id: string; number: string; title: string; level: Level; due_date: string | null; closed_at: string | null; provider_name: string | null; owner_name: string };
type Event = {
  id: string; old_status: ProviderStatus | null; new_status: ProviderStatus | null; decided_as: string; note: string; article: string; follow_up_on: string | null;
  operation_impact: boolean | null; impact_note: string | null; operation_decision: string | null; created_at: string;
  service: { scope: string; provider: { name: string } };
};
type Rejection = { reason_key: string; reason: string; note: string; created_at: string; service: { scope: string; provider: { name: string } } };
type Params = Promise<Record<string, string | string[] | undefined>>;

const CELL = "border border-slate-500 p-2 align-top";
// Karar ile hizmet arasında iki bağ vardır (service_id ve hizmetin last_event_id'si); hangisi olduğu yazılır.
const service = (fkey: string) => `service:provider_services!${fkey}!inner(scope, provider:service_providers!inner(name))`;

function Table({ label, head, rows }: { label: string; head: string[]; rows: { key: string; cells: React.ReactNode[] }[] }) {
  if (rows.length === 0) return <p>Kayıt yok.</p>;
  return (
    <div role="region" aria-label={label} tabIndex={0} className="overflow-x-auto print:overflow-visible">
      <table className="w-full border-collapse text-left text-xs">
        <thead><tr>{head.map((h) => <th key={h} scope="col" className={`${CELL} bg-slate-100`}>{h}</th>)}</tr></thead>
        <tbody>{rows.map((r) => <tr key={r.key} className="break-inside-avoid">{r.cells.map((c, i) => <td key={head[i]} className={CELL}>{c}</td>)}</tr>)}</tbody>
      </table>
    </div>
  );
}

async function ReportContent({ searchParams }: { searchParams: Params }) {
  const { supabase, isDirector, isAccountable } = await requireFull();
  if (!isDirector && !isAccountable) notFound();
  const today = istanbulToday();
  const q = quarterOf((await searchParams).donem, today);
  // Çeyreğin sınırları İstanbul günüdür.
  const from = `${q.from}T00:00:00+03:00`;
  const to = `${q.to}T23:59:59.999+03:00`;
  const [findings, events, rejections] = await Promise.all([
    supabase.from("findings_status").select("id, number, title, level, due_date, closed_at, provider_name, owner_name").not("provider_service_id", "is", null).neq("level", "gozlem").lt("due_date", q.to)
      // Dönemden önce kapananlar rapora girmez.
      .or(`closed_at.is.null,closed_at.gte."${from}"`).order("due_date").returns<Finding[]>(),
    supabase.from("provider_status_events").select(`id, old_status, new_status, decided_as, note, article, follow_up_on, operation_impact, impact_note, operation_decision, created_at, ${service("provider_status_events_service_id_fkey")}`)
      .gte("created_at", from).lte("created_at", to).order("seq").returns<Event[]>(),
    supabase.from("provider_reason_answers").select(`reason_key, reason, note, created_at, ${service("provider_reason_answers_service_id_fkey")}`).eq("answer", "ret").gte("created_at", from).lte("created_at", to).order("created_at").returns<Rejection[]>(),
  ]);
  const failed = findings.error ?? events.error ?? rejections.error;
  if (failed) {
    console.error("üç aylık rapor sorgusu başarısız:", failed.message);
    return <p className="text-red-700">Rapor yüklenemedi, sayfayı yenileyin.</p>;
  }
  const late = overdueIn(findings.data ?? [], q, today);
  const name = (s: Event["service"]) => `${s.provider.name} (${s.scope})`;

  return (
    <article className="space-y-6 text-sm">
      <div className="flex flex-wrap items-center gap-3 print:hidden">
        <Link href="/saglayicilar" className="underline">← Genel bakış</Link>
        <Link href={`/saglayicilar/rapor?donem=${shiftQuarter(q, -1)}`} className="rounded border px-3 py-2">Önceki çeyrek</Link>
        {q.to < today && <Link href={`/saglayicilar/rapor?donem=${shiftQuarter(q, 1)}`} className="rounded border px-3 py-2">Sonraki çeyrek</Link>}
        <PrintButton />
      </div>
      <header>
        <h1 className="text-lg font-semibold">Tedarikçi denetimi üç aylık raporu, {q.label}</h1>
        <p>{formatDate(q.from)} – {formatDate(q.to)}{q.to >= today && ". Çeyrek henüz bitmedi."} Düzenleme tarihi: {formatDate(today)}</p>
        <p className="text-xs text-slate-600">SHT-UYUMLULUK İZLEME Madde 9(16), P-QM-007 5.10(5)</p>
      </header>
      <section className="space-y-2">
        <h2 className="font-semibold">Süresinde kapatılamayan bulgular ({late.length})</h2>
        <Table label="Süresinde kapatılamayan bulgular" head={["Bulgu", "Firma", "Seviye", "Son gün", "Gecikme", "Durum"]} rows={late.map((f) => ({ key: f.id, cells: [
          <>{f.number}<span className="block">{f.title}</span></>, f.provider_name ?? "-", LEVEL_LABEL[f.level], formatDate(f.due_date), `${f.late} gün`, f.closed_on ? `${formatDate(f.closed_on)} tarihinde kapandı` : "Açık"] }))} />
      </section>
      <section className="space-y-2">
        <h2 className="font-semibold">Statü kararları ({events.data?.length ?? 0})</h2>
        <Table label="Statü kararları" head={["Tarih", "Firma", "Karar", "Gerekçe", "Operasyona etki"]} rows={(events.data ?? []).map((e) => ({ key: e.id, cells: [
          formatDate(istanbulDay(e.created_at)), name(e.service),
          <>{statusLabel(e.old_status)} → {statusLabel(e.new_status)}<span className="block text-slate-600">{e.decided_as === "direktor" ? "Direktör" : "Sorumlu Müdür"}{e.operation_decision && `: ${OPERATION_DECISION_LABEL[e.operation_decision]}`}</span></>,
          <>{e.note}{e.follow_up_on && <span className="block">Takip tarihi: {formatDate(e.follow_up_on)}</span>}</>,
          e.operation_impact === null ? "-" : e.operation_impact ? e.impact_note : "Yok"] }))} />
      </section>
      <section className="space-y-2">
        <h2 className="font-semibold">Kabul edilmeyen öneriler ({rejections.data?.length ?? 0})</h2>
        <Table label="Kabul edilmeyen öneriler" head={["Tarih", "Firma", "Öneri nedeni", "Gerekçe"]} rows={(rejections.data ?? []).map((r) => ({ key: `${r.created_at}:${r.reason_key}`, cells: [formatDate(istanbulDay(r.created_at)), name(r.service), r.reason, r.note] }))} />
      </section>
    </article>
  );
}

export default function QuarterReportPage({ searchParams }: { searchParams: Params }) {
  return (
    <main className="mx-auto w-full max-w-5xl p-6 print:p-0">
      <Suspense fallback={<p className="text-slate-600">Yükleniyor…</p>}><ReportContent searchParams={searchParams} /></Suspense>
    </main>
  );
}
