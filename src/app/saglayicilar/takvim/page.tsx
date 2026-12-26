import Link from "next/link";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { AUDIT_ROW_COLUMNS, PHASE_LABEL, PURPOSE_LABEL, auditPhase, monthIn, planPurposes, type AuditRow, type Purpose } from "@/lib/providers/audits";
import { isMonth, monthTitle, shiftMonth } from "@/lib/providers/calendar";
import { SERVICE_TYPE_LABEL, SERVICE_TYPES, type RegisterRow } from "@/lib/providers/labels";
import { auditorsFor } from "../auditors";
import { AuditTable, PHASE_CLASS } from "../audit-table";
import { INPUT } from "../fields";
import { requireFull } from "../session";
import { ProviderShell } from "../shell";
import { ResponsiveTable, type Column } from "../table";
import { MonthView } from "./month-view";
import { PlanForm } from "./plan-form";

const MONTHS = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"];
type FirstReport = { id: string; number: string; provider_service_id: string; reported_at: string };
type Params = Promise<Record<string, string | string[] | undefined>>;
const serviceName = (r: RegisterRow) => `${SERVICE_TYPE_LABEL[r.service_type]}${r.station ? `, ${r.station}` : ""}`;

function Chip({ audit, today }: { audit: AuditRow; today: string }) {
  const phase = auditPhase(audit, today);
  const day = audit.performed_on ?? audit.planned_date;
  return (
    <Link href={`/denetim/${audit.id}`} title={`${audit.number}, ${PURPOSE_LABEL[audit.purpose]}, ${PHASE_LABEL[phase]}`}
      className={`block rounded px-1 py-1 text-center text-xs ${PHASE_CLASS[phase]}`}>
      {day.slice(8, 10)}<span className="sr-only">.{day.slice(5, 7)} {PURPOSE_LABEL[audit.purpose]}, {PHASE_LABEL[phase]}</span>
    </Link>
  );
}

async function CalendarContent({ searchParams }: { searchParams: Params }) {
  const { supabase, isDirector } = await requireFull();
  const q = await searchParams;
  const today = istanbulToday();
  const yearly = q.gorunum === "yil";
  const asked = typeof q.yil === "string" && /^20\d{2}$/.test(q.yil) ? q.yil : today.slice(0, 4);
  // Yıl görünümünden aya dönünce bu yılsa bugünün ayı, başka yılsa ocak açılır.
  const month = isMonth(q.ay) ? q.ay : asked === today.slice(0, 4) ? today.slice(0, 7) : `${asked}-01`;
  const year = yearly ? Number(asked) : Number(month.slice(0, 4));
  const service = SERVICE_TYPES.find((t) => t === q.hizmet);

  const audits = () => supabase.from("audits_status").select(AUDIT_ROW_COLUMNS).not("provider_service_id", "is", null);
  const [register, inYear, open, firstReports, decisions, holidays] = await Promise.all([
    supabase.from("provider_register").select("*").order("name").returns<RegisterRow[]>(),
    // Önceki yılın sonunda planlanıp bu yıl yapılan denetim de görünsün.
    audits().neq("status", "iptal").gte("planned_date", `${year - 1}-07-01`).lte("planned_date", `${year}-12-31`).order("planned_date").returns<AuditRow[]>(),
    audits().not("status", "in", "(raporlandi,iptal)").order("planned_date").returns<AuditRow[]>(),
    supabase.from("audits").select("id, number, provider_service_id, reported_at").eq("purpose", "ilk").eq("status", "raporlandi").order("reported_at").returns<FirstReport[]>(),
    supabase.from("provider_status_events").select("service_id, created_at").order("created_at").returns<{ service_id: string; created_at: string }[]>(),
    supabase.from("public_holidays").select("day, name").gte("day", `${year}-01-01`).lte("day", `${year}-12-31`).returns<{ day: string; name: string }[]>(),
  ]);
  const failed = register.error ?? inYear.error ?? open.error ?? firstReports.error ?? decisions.error ?? holidays.error;
  if (failed) {
    console.error("takvim sorgusu başarısız:", failed.message);
    return <p className="text-red-700">Takvim yüklenemedi, sayfayı yenileyin.</p>;
  }
  const rows = (register.data ?? []).filter((r) => !service || r.service_type === service);
  const ids = new Set(rows.map((r) => r.id));
  const byService = Map.groupBy((inYear.data ?? []).filter((a) => monthIn(year, a.performed_on ?? a.planned_date) !== null), (a) => a.provider_service_id);
  const auditable = rows.filter((r) => planPurposes(r).length > 0);
  const shown = auditable.filter((r) => r.status || byService.has(r.id));
  // Periyodik veya ilk değerlendirmesi planlanmamış kayıtlar, son tarihi yakın olan önce.
  const planned = new Set((open.data ?? []).filter((a) => a.purpose === "ilk" || a.purpose === "periyodik").map((a) => a.provider_service_id));
  // İlk değerlendirmesi raporlanmış aday plan değil karar bekler. Diziler tarih sıralı: Map'te en yenisi kalır.
  const reportOf = new Map((firstReports.data ?? []).map((a) => [a.provider_service_id, a]));
  const decidedAt = new Map((decisions.data ?? []).map((d) => [d.service_id, Date.parse(d.created_at)]));
  const awaiting = auditable.filter((r) => !r.status && !planned.has(r.id) && reportOf.has(r.id) && Date.parse(reportOf.get(r.id)!.reported_at) > (decidedAt.get(r.id) ?? 0));
  const unplanned = auditable.filter((r) => !planned.has(r.id) && (r.status || !reportOf.has(r.id))).sort((a, b) => (a.next_evaluation_on ?? "9999").localeCompare(b.next_evaluation_on ?? "9999"));

  const link = (params: Record<string, string>) => `/saglayicilar/takvim?${new URLSearchParams({ ...params, ...(service ? { hizmet: service } : {}) })}`;
  const view: Record<string, string> = yearly ? { gorunum: "yil", yil: String(year) } : { ay: month };
  const url = (patch: Record<string, string>) => link({ ...view, ...patch });
  const target = isDirector ? auditable.find((r) => r.id === q.planla) : undefined;
  let plan: { purposes: Purpose[]; errors: Partial<Record<Purpose, string | null>>; auditors: [string, string][] } | null = null;
  if (target) {
    const purposes = planPurposes(target).filter((p) => p !== "periyodik" || !planned.has(target.id));
    const [auditors, ...errors] = await Promise.all([
      auditorsFor(supabase, target.area_code, target.manager_id),
      ...purposes.map((p) => supabase.rpc("provider_audit_method_error", { p_service: target.id, p_purpose: p, p_method: "yazili" })),
    ]);
    const rpcError = errors.find((e) => e.error)?.error;
    if (rpcError) console.error("yöntem kuralı okunamadı:", rpcError.message);
    plan = { purposes, auditors, errors: Object.fromEntries(purposes.map((p, i) => [p, errors[i].error ? "Kural okunamadı, sayfayı yenileyin" : (errors[i].data as string | null)])) };
  }

  const columns: Column<RegisterRow>[] = [
    { head: "Firma", cell: (r) => <Link href={`/saglayicilar/firmalar/${r.provider_id}?hizmet=${r.id}&sekme=denetimler`} className="underline">{r.name}</Link> },
    { head: "Hizmet", cell: serviceName },
    { head: "En geç", cell: (r) => (r.next_evaluation_on ? <span className={r.next_evaluation_on < today ? "font-medium text-red-800" : ""}>{formatDate(r.next_evaluation_on)}{r.next_evaluation_on < today && " (geçti)"}</span> : r.status ? "-" : "Hizmet başlamadan") },
    ...(isDirector ? [{ head: "Planla", cell: (r: RegisterRow) => <Link href={`${url({ planla: r.id })}#planla`} className="inline-block rounded border px-3 py-1">Planla</Link> }] : []),
  ];

  return (
    <div className="space-y-8 text-sm">
      {target && plan && (
        <section id="planla" className="scroll-mt-4 rounded border-2 border-slate-900 p-4">
          <h2 className="mb-3 text-lg font-semibold">Denetim planla: {target.name}, {serviceName(target)}</h2>
          {plan.auditors.length === 0 ? (
            <p>Bu saha için yetkili denetçi yok. <Link href="/denetim/formlar" className="underline">Denetçi yetkisi verin</Link>.</p>
          ) : (
            <PlanForm key={target.id} serviceId={target.id} purposes={plan.purposes} writtenErrors={plan.errors} auditors={plan.auditors} due={target.next_evaluation_on} today={today} />
          )}
          <p className="mt-3"><Link href={url({})} className="underline">Kapat</Link></p>
        </section>
      )}

      <section>
        <div className="mb-3 flex flex-wrap items-end gap-3">
          {[-1, 0, 1].map((by) => {
            if (by === 0) return <h2 key={by} className="min-w-32 py-2 text-center text-lg font-semibold">{yearly ? year : monthTitle(month)}</h2>;
            const to = yearly ? String(year + by) : shiftMonth(month, by);
            return <Link key={by} href={url(yearly ? { yil: to } : { ay: to })} aria-label={yearly ? `${to} yılı` : monthTitle(to)} className="rounded border px-3 py-2">{by < 0 ? "←" : "→"}</Link>;
          })}
          <nav aria-label="Takvim görünümü" className="flex overflow-hidden rounded border">
            {[{ label: "Ay", on: !yearly, href: link(yearly ? { yil: String(year) } : view) }, { label: "Yıl", on: yearly, href: link({ gorunum: "yil", yil: String(year) }) }].map(({ label, on, href }) => (
              <Link key={label} href={href} aria-current={on ? "page" : undefined}
                className={`px-3 py-2 ${on ? "bg-slate-900 text-white" : ""}`}>{label}</Link>
            ))}
          </nav>
          <form className="flex items-end gap-2">
            {yearly ? <><input type="hidden" name="gorunum" value="yil" /><input type="hidden" name="yil" value={year} /></> : <input type="hidden" name="ay" value={month} />}
            <label className="flex flex-col gap-1">Hizmet
              <select name="hizmet" defaultValue={service ?? ""} className={INPUT}>
                <option value="">Tümü</option>
                {SERVICE_TYPES.map((t) => <option key={t} value={t}>{SERVICE_TYPE_LABEL[t]}</option>)}
              </select>
            </label>
            <button type="submit" className="rounded border px-3 py-2">Süz</button>
          </form>
        </div>
        <ul className="mb-3 flex flex-wrap gap-2 text-xs">
          {(["planlandi", "suruyor", "tamamlandi", "gecikti"] as const).map((p) => <li key={p} className={`rounded px-2 py-1 ${PHASE_CLASS[p]}`}>{PHASE_LABEL[p]}</li>)}
          <li className="rounded border-2 border-amber-700 px-2 py-1">{yearly ? "Son ay" : "Son gün"}</li>
        </ul>
        {!yearly && (
          <MonthView month={month} today={today} holidays={holidays.data ?? []}
            audits={(inYear.data ?? []).filter((a) => ids.has(a.provider_service_id) && (a.performed_on ?? a.planned_date).startsWith(month))}
            deadlines={auditable.flatMap((r) => (r.next_evaluation_on?.startsWith(month) ? [{ id: r.id, name: r.name, day: r.next_evaluation_on, href: `/saglayicilar/firmalar/${r.provider_id}?hizmet=${r.id}&sekme=denetimler` }] : []))} />
        )}
        {yearly && shown.length === 0 && <p className="text-slate-600">Takvimde firma yok.</p>}
        {yearly && shown.length > 0 && (
          <table className="hidden w-full table-fixed border-collapse md:table">
            <thead><tr><th scope="col" className="w-48 border p-2 text-left">Firma</th>{MONTHS.map((m) => <th key={m} scope="col" className="border p-1 text-xs">{m}</th>)}</tr></thead>
            <tbody>
              {shown.map((r) => (
                <tr key={r.id} className="align-top">
                  <th scope="row" className="break-words border p-2 text-left font-normal">{r.name}<span className="block text-xs text-slate-600">{serviceName(r)}</span></th>
                  {MONTHS.map((m, i) => {
                    const last = monthIn(year, r.next_evaluation_on) === i;
                    return (
                      <td key={m} className={`p-1 ${last ? "border-2 border-amber-700" : "border"}`}>
                        {last && <span className="sr-only">Son ay: en geç {formatDate(r.next_evaluation_on)}</span>}
                        <div className="space-y-1">{(byService.get(r.id) ?? []).filter((a) => monthIn(year, a.performed_on ?? a.planned_date) === i).map((a) => <Chip key={a.id} audit={a} today={today} />)}</div>
                      </td>
                    );
                  })}
                </tr>
              ))}
            </tbody>
          </table>
        )}
        {yearly && <ul className="space-y-3 md:hidden">
          {shown.map((r) => (
            <li key={r.id} className="rounded border p-3">
              <p className="font-medium">{r.name}</p>
              <p className="text-slate-600">{serviceName(r)}. En geç: {formatDate(r.next_evaluation_on)}</p>
              <ul className="mt-2 space-y-1">
                {(byService.get(r.id) ?? []).map((a) => {
                  const phase = auditPhase(a, today);
                  return <li key={a.id}><Link href={`/denetim/${a.id}`} className="underline">{formatDate(a.performed_on ?? a.planned_date)} {PURPOSE_LABEL[a.purpose]}</Link> <span className={`rounded px-2 py-0.5 text-xs ${PHASE_CLASS[phase]}`}>{PHASE_LABEL[phase]}</span></li>;
                })}
              </ul>
            </li>
          ))}
        </ul>}
      </section>

      <section>
        <h2 className="mb-3 text-lg font-semibold">Yapılacak denetimler</h2>
        <AuditTable rows={(open.data ?? []).filter((a) => ids.has(a.provider_service_id))} today={today} empty="Planlanmış denetim yok." />
      </section>
      {awaiting.length > 0 && (
        <section>
          <h2 className="mb-3 text-lg font-semibold">Karar bekleyenler</h2>
          <ul className="space-y-2">
            {awaiting.map((r) => {
              const report = reportOf.get(r.id)!;
              return (
                <li key={r.id}>
                  <Link href={`/saglayicilar/firmalar/${r.provider_id}?hizmet=${r.id}`} className="underline">{r.name}</Link>, {serviceName(r)}: ilk değerlendirme raporu onaylandı (<Link href={`/denetim/${report.id}/rapor`} className="underline">{report.number}</Link>), onaylı liste kararı bekleniyor.
                </li>
              );
            })}
          </ul>
        </section>
      )}
      <section>
        <h2 className="mb-3 text-lg font-semibold">Henüz planlanmayanlar</h2>
        <ResponsiveTable rows={unplanned} columns={columns} empty="Planlanmamış denetim yok." />
      </section>
    </div>
  );
}

export default function CalendarPage({ searchParams }: { searchParams: Params }) {
  return <ProviderShell title="Denetim takvimi"><CalendarContent searchParams={searchParams} /></ProviderShell>;
}
