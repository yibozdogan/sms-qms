import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { AuditTabs } from "@/components/audit-tabs";
import { formatDate } from "@/lib/format";
import { ActionForm } from "@/app/bulgular/action-form";
import {
  AUDIT_STATUS_LABEL, AUDIT_TYPE_LABEL, INTERNAL_AUDIT_TYPES, INTERVAL_STATUS_LABEL, type AuditStatus, type AuditType,
} from "@/lib/audits/labels";
import { approveProgram, createProgram, planAudit } from "./actions";

const INPUT = "rounded border px-2 py-1";
const BTN = "rounded bg-slate-900 px-3 py-1 text-white";
const INTERVAL_CLASS: Record<string, string> = {
  never: "bg-orange-100 text-orange-800",
  overdue: "bg-red-100 text-red-800",
  due_soon: "bg-yellow-100 text-yellow-800",
  ok: "bg-green-100 text-green-800",
};
const STATUS_CLASS: Record<AuditStatus, string> = {
  planlandi: "bg-slate-100 text-slate-800",
  yurutuluyor: "bg-blue-100 text-blue-800",
  tamamlandi: "bg-blue-100 text-blue-800",
  onay_bekliyor: "bg-amber-100 text-amber-900",
  raporlandi: "bg-green-100 text-green-800",
  iptal: "bg-slate-100 text-slate-500 line-through",
};

type AreaRow = {
  id: string; code: string; name: string; max_interval_months: number; last_audit_on: string | null; next_planned_on: string | null;
  due_by: string | null; interval_status: string; next_exceeds_limit: boolean;
};
type Program = { id: string; title: string; period_start: string; period_end: string; status: "taslak" | "onayli"; approved_at: string | null };
type AuditRow = {
  id: string; number: string; title: string; type: AuditType; status: AuditStatus; planned_date: string; original_planned_date: string;
  area_code: string; lead_auditor_name: string; program_title: string | null; overdue: boolean; finding_count: number;
};

async function AuditsContent() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [areas, programs, audits, auths, people, isCm, isAm] = await Promise.all([
    supabase.from("audit_area_status").select("*").eq("active", true).order("code").returns<AreaRow[]>(),
    supabase.from("audit_programs").select("id, title, period_start, period_end, status, approved_at").order("period_start", { ascending: false }).returns<Program[]>(),
    supabase.from("audits_status").select("id, number, title, type, status, planned_date, original_planned_date, area_code, lead_auditor_name, program_title, overdue, finding_count")
      .is("provider_service_id", null).order("planned_date").returns<AuditRow[]>(),
    supabase.from("auditor_authorizations").select("auditor_id").eq("active", true),
    supabase.from("profiles").select("id, full_name").eq("active", true).order("full_name"),
    supabase.rpc("is_cm_editor"),
    supabase.rpc("has_role", { r: "accountable_manager" }),
  ]);
  if (areas.error || programs.error || audits.error) {
    console.error("denetim sorguları başarısız:", areas.error?.message, programs.error?.message, audits.error?.message);
    return <p className="text-red-700">Denetim bilgileri yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }
  const auditorIds = new Set((auths.data ?? []).map((a) => a.auditor_id));
  const auditors = (people.data ?? []).filter((p) => auditorIds.has(p.id));
  const draftOrApproved = (programs.data ?? []);

  return (
    <>
      <section className="mb-8">
        <h2 className="mb-2 text-lg font-semibold">Saha durumu</h2>
        <p className="mb-2 text-xs text-slate-500">Her saha en geç azami aralıkta (en çok 24 ay) bir denetlenir (SHT-UYUMLULUK İZLEME 9(5)).</p>
        {(areas.data ?? []).length === 0 ? (
          <p className="text-slate-500">Saha yok. <Link href="/bulgular/sahalar" className="underline">Saha ekleyin</Link>.</p>
        ) : (
          <table className="w-full text-left text-sm">
            <thead><tr className="border-b"><th className="py-2">Saha</th><th>Son denetim</th><th>Sınır</th><th>Sonraki plan</th><th>Durum</th></tr></thead>
            <tbody>
              {(areas.data ?? []).map((a) => (
                <tr key={a.id} className="border-b">
                  <td className="py-2">{a.code} — {a.name}</td>
                  <td>{formatDate(a.last_audit_on)}</td>
                  <td>{formatDate(a.due_by)}</td>
                  <td>
                    {formatDate(a.next_planned_on)}
                    {a.next_exceeds_limit && <span className="ml-2 rounded bg-red-100 px-1 text-xs text-red-800">sınırdan sonra</span>}
                  </td>
                  <td><span className={`rounded px-2 py-0.5 text-xs ${INTERVAL_CLASS[a.interval_status]}`}>{INTERVAL_STATUS_LABEL[a.interval_status]}</span></td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>

      <section className="mb-8">
        <h2 className="mb-2 text-lg font-semibold">Programlar</h2>
        {draftOrApproved.length === 0 && <p className="mb-2 text-slate-500">Program yok.</p>}
        <ul className="mb-3 space-y-2 text-sm">
          {draftOrApproved.map((p) => (
            <li key={p.id} className="flex flex-wrap items-center gap-3 rounded border p-2">
              <span className="font-medium">{p.title}</span>
              <span>{formatDate(p.period_start)} – {formatDate(p.period_end)}</span>
              <span className={`rounded px-2 py-0.5 text-xs ${p.status === "onayli" ? "bg-green-100 text-green-800" : "bg-yellow-100 text-yellow-800"}`}>
                {p.status === "onayli" ? "Sorumlu müdür onaylı" : "Taslak"}
              </span>
              {p.status === "taslak" && isAm.data && (
                <ActionForm action={approveProgram} className="ml-auto flex items-center gap-2">
                  <input type="hidden" name="program_id" value={p.id} />
                  <button type="submit" className={BTN}>Programı onayla</button>
                </ActionForm>
              )}
            </li>
          ))}
        </ul>
        {isCm.data && (
          <ActionForm action={createProgram} okText="Program eklendi." className="flex flex-wrap items-end gap-3 text-sm">
            <label className="flex flex-col gap-1">Program adı<input name="title" className={INPUT} placeholder="2027 Uyumluluk İzleme Programı" required /></label>
            <label className="flex flex-col gap-1">Başlangıç<input type="date" name="period_start" className={INPUT} required /></label>
            <label className="flex flex-col gap-1">Bitiş (en az 12 ay)<input type="date" name="period_end" className={INPUT} required /></label>
            <button type="submit" className={BTN}>Program ekle</button>
          </ActionForm>
        )}
      </section>

      <section className="mb-8">
        <h2 className="mb-2 text-lg font-semibold">Denetimler</h2>
        {(audits.data ?? []).length === 0 ? (
          <p className="mb-3 text-slate-500">Denetim yok.</p>
        ) : (
          <table className="mb-4 w-full text-left text-sm">
            <thead><tr className="border-b"><th className="py-2">No</th><th>Denetim</th><th>Tür</th><th>Saha</th><th>Baş denetçi</th><th>Tarih</th><th>Durum</th><th>Bulgu</th></tr></thead>
            <tbody>
              {(audits.data ?? []).map((a) => (
                <tr key={a.id} className="border-b">
                  <td className="whitespace-nowrap py-2"><Link href={`/denetim/${a.id}`} className="font-medium hover:underline">{a.number}</Link></td>
                  <td>{a.title}</td>
                  <td className="text-xs">{AUDIT_TYPE_LABEL[a.type]}</td>
                  <td>{a.area_code}</td>
                  <td>{a.lead_auditor_name}</td>
                  <td className="whitespace-nowrap">
                    {formatDate(a.planned_date)}
                    {a.planned_date !== a.original_planned_date && <span className="ml-1 text-xs text-slate-500">(ilk {formatDate(a.original_planned_date)})</span>}
                    {a.overdue && <span className="ml-1 rounded bg-red-100 px-1 text-xs text-red-800">gecikti</span>}
                  </td>
                  <td><span className={`rounded px-2 py-0.5 text-xs ${STATUS_CLASS[a.status]}`}>{AUDIT_STATUS_LABEL[a.status]}</span></td>
                  <td>{a.finding_count}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
        {isCm.data && (
          <details className="rounded border p-3 text-sm">
            <summary className="cursor-pointer font-medium">Denetim planla</summary>
            {auditors.length === 0 ? (
              <p className="mt-2 text-slate-600">Önce <Link href="/denetim/formlar" className="underline">denetçi yetkisi</Link> tanımlayın.</p>
            ) : (
              <ActionForm action={planAudit} okText="Denetim planlandı." className="mt-3 grid grid-cols-2 gap-3">
                <label className="flex flex-col gap-1">Program
                  <select name="program_id" className={INPUT} defaultValue={draftOrApproved[0]?.id ?? ""}>
                    <option value="">— (plansız / takip)</option>
                    {draftOrApproved.map((p) => <option key={p.id} value={p.id}>{p.title}</option>)}
                  </select>
                </label>
                <label className="flex flex-col gap-1">Tür
                  <select name="type" className={INPUT} defaultValue="planli">
                    {INTERNAL_AUDIT_TYPES.map((t) => <option key={t} value={t}>{AUDIT_TYPE_LABEL[t]}</option>)}
                  </select>
                </label>
                <label className="flex flex-col gap-1">Saha
                  <select name="area_id" className={INPUT} required>
                    {(areas.data ?? []).map((a) => <option key={a.id} value={a.id}>{a.code} — {a.name}</option>)}
                  </select>
                </label>
                <label className="flex flex-col gap-1">Baş denetçi
                  <select name="lead_auditor_id" className={INPUT} required>
                    {auditors.map((p) => <option key={p.id} value={p.id}>{p.full_name}</option>)}
                  </select>
                </label>
                <label className="flex flex-col gap-1">Başlık<input name="title" className={INPUT} required /></label>
                <label className="flex flex-col gap-1">Planlanan tarih<input type="date" name="planned_date" className={INPUT} required /></label>
                <div className="col-span-2">
                  <button type="submit" className={BTN}>Planla</button>
                  <span className="ml-3 text-xs text-slate-500">Denetçi yetkili olmalı ve sahanın idari sorumlusu olmamalı (9(7), 9(8)).</span>
                </div>
              </ActionForm>
            )}
          </details>
        )}
      </section>
    </>
  );
}

export default function AuditsPage() {
  return (
    <main className="mx-auto w-full max-w-6xl p-6">
      <AppNav />
      <AuditTabs />
      <h1 className="mb-6 text-2xl font-semibold">İç denetim programı</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <AuditsContent />
      </Suspense>
    </main>
  );
}
