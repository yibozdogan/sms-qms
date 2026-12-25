import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { auditRefs } from "@/components/ref-badges";
import { formatDate } from "@/lib/format";
import { AUDIT_STATUS_LABEL, AUDIT_TYPE_LABEL, CHECKLIST_RESULT_LABEL, type AuditStatus, type AuditType, type ChecklistResult } from "@/lib/audits/labels";
import { LEVEL_LABEL, STATUS_LABEL, type Level, type Status } from "@/lib/findings/labels";
import { PrintButton } from "./print-button";
import { ProviderReport } from "./provider-report";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type Audit = {
  id: string; provider_service_id: string | null; number: string; title: string; type: AuditType; status: AuditStatus; planned_date: string; original_planned_date: string;
  reschedule_reason: string | null; lead_auditor_name: string; area_code: string; area_name: string; program_title: string | null;
  started_at: string | null; reported_at: string | null; report_summary: string | null;
};
type Item = {
  sort_order: number; question: string; result: ChecklistResult | null; evidence_note: string | null; finding_id: string | null;
  requirement: { ref: string; revision: { regulation: { code: string } } } | null;
  files: { file_name: string }[];
  refs: { sort_order: number; note: string | null; requirement: { ref: string; revision: { regulation: { code: string } } } | null }[];
};
type Finding = { id: string; number: string; level: Level; status: Status; title: string; due_date: string | null; owner_name: string; repeat_of_number: string | null };

function dateTime(ts: string | null): string {
  if (!ts) return "-";
  return new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(ts));
}

// Yazdırılabilir denetim raporu: tarayıcının "PDF olarak kaydet" çıktısı denetim kaydı olarak saklanabilir (9(18)).
type Props = { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> };

async function ReportContent({ params, searchParams }: Props) {
  await io();
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: a }, { data: items }, { data: findings }] = await Promise.all([
    supabase.from("audits_status").select("*").eq("id", id).maybeSingle<Audit>(),
    supabase.from("audit_checklist_items")
      .select("sort_order, question, result, evidence_note, finding_id, files:audit_evidence_files(file_name), requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code))), refs:audit_checklist_item_refs(sort_order, note, requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code))))")
      .eq("audit_id", id).order("sort_order").returns<Item[]>(),
    supabase.from("findings_status").select("id, number, level, status, title, due_date, owner_name, repeat_of_number").eq("audit_id", id).order("number").returns<Finding[]>(),
  ]);
  if (!a) notFound();
  if (a.provider_service_id) {
    const { rev } = await searchParams;
    return <ProviderReport supabase={supabase} auditId={a.id} revision={typeof rev === "string" && /^\d{1,3}$/.test(rev) ? Number(rev) : null} />;
  }
  const findingNo = new Map((findings ?? []).map((f) => [f.id, f.number]));
  const count = (r: ChecklistResult) => (items ?? []).filter((i) => i.result === r).length;

  return (
    <article className="text-sm">
      <div className="mb-4 flex items-center justify-between print:hidden">
        <Link href={`/denetim/${a.id}`} className="hover:underline">← Denetime dön</Link>
        <PrintButton />
      </div>
      <header className="mb-4 border-b pb-3">
        <h1 className="text-xl font-semibold">Denetim raporu {a.number}</h1>
        <p>{a.title}</p>
        {a.status !== "raporlandi" && <p className="mt-1 font-medium text-amber-800">Taslak: denetim durumu {AUDIT_STATUS_LABEL[a.status]}</p>}
      </header>
      <dl className="mb-4 grid grid-cols-[11rem_1fr] gap-x-4 gap-y-1">
        <dt className="text-slate-500">Saha</dt><dd>{a.area_code} — {a.area_name}</dd>
        <dt className="text-slate-500">Tür / program</dt><dd>{AUDIT_TYPE_LABEL[a.type]}{a.program_title ? ` · ${a.program_title}` : ""}</dd>
        <dt className="text-slate-500">Baş denetçi</dt><dd>{a.lead_auditor_name}</dd>
        <dt className="text-slate-500">Planlanan</dt>
        <dd>{formatDate(a.planned_date)}{a.planned_date !== a.original_planned_date ? ` (ilk plan ${formatDate(a.original_planned_date)}; ${a.reschedule_reason})` : ""}</dd>
        <dt className="text-slate-500">İcra</dt><dd>{dateTime(a.started_at)} – {dateTime(a.reported_at)}</dd>
        <dt className="text-slate-500">Sonuç</dt>
        <dd>{(items ?? []).length} soru: {count("uygun")} uygun, {count("uygunsuz")} uygunsuz, {count("gozlem")} gözlem, {count("uygulanmaz")} uygulanmaz · {(findings ?? []).length} bulgu</dd>
        <dt className="text-slate-500">Özet</dt><dd className="whitespace-pre-line">{a.report_summary ?? "-"}</dd>
      </dl>

      <h2 className="mb-2 font-semibold">Kontrol formu</h2>
      <table className="mb-4 w-full border-collapse text-left text-xs [&_td]:pr-2 [&_th]:pr-2">
        <thead><tr className="border-b"><th className="py-1">#</th><th>Soru</th><th>Madde</th><th>Sonuç</th><th>Kanıt</th><th>Bulgu</th></tr></thead>
        <tbody>
          {(items ?? []).map((i) => (
            <tr key={i.sort_order} className="border-b align-top">
              <td className="py-1">{i.sort_order}</td>
              <td>{i.question}</td>
              <td>{auditRefs(i.refs).map((r) => r.label).join(", ") || "-"}</td>
              <td>{i.result ? CHECKLIST_RESULT_LABEL[i.result] : "-"}</td>
              <td>{i.evidence_note ?? ""}{i.files.length > 0 && <div className="text-slate-500">Ek: {i.files.map((f) => f.file_name).join(", ")}</div>}</td>
              <td>{i.finding_id ? findingNo.get(i.finding_id) ?? "" : ""}</td>
            </tr>
          ))}
        </tbody>
      </table>

      <h2 className="mb-2 font-semibold">Bulgular</h2>
      {(findings ?? []).length === 0 ? <p className="mb-4">Bulgu yok.</p> : (
        <table className="mb-4 w-full border-collapse text-left text-xs [&_td]:pr-2 [&_th]:pr-2">
          <thead><tr className="border-b"><th className="py-1">No</th><th>Seviye</th><th>Bulgu</th><th>Sorumlu</th><th>Vade</th><th>Durum</th></tr></thead>
          <tbody>
            {(findings ?? []).map((f) => (
              <tr key={f.id} className="border-b align-top">
                <td className="py-1">{f.number}</td>
                <td>{LEVEL_LABEL[f.level]}</td>
                <td>{f.title}{f.repeat_of_number ? ` (tekrar: ${f.repeat_of_number})` : ""}</td>
                <td>{f.owner_name}</td>
                <td>{formatDate(f.due_date)}</td>
                <td>{STATUS_LABEL[f.status]}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      <div className="mt-10 grid grid-cols-2 gap-8">
        <div className="border-t pt-1">Baş denetçi: {a.lead_auditor_name}</div>
        <div className="border-t pt-1">Uyumluluk izleme yöneticisi</div>
      </div>
      <p className="mt-6 text-[10px] text-slate-500">Çıktı zamanı: {dateTime(new Date().toISOString())} · SHT-UYUMLULUK İZLEME 9(18) gereği 5 yıl saklanır.</p>
    </article>
  );
}

export default function AuditReportPage(props: Props) {
  return (
    <main className="mx-auto w-full max-w-4xl p-6 print:p-0">
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <ReportContent {...props} />
      </Suspense>
    </main>
  );
}
