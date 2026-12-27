import Link from "next/link";
import { notFound } from "next/navigation";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { AUDIT_ROW_COLUMNS, planPurposes, type AuditRow } from "@/lib/providers/audits";
import {
  DOCUMENT_STATE_LABEL, DOCUMENT_TYPE_LABEL, FREE_DOCUMENT_TYPES, METHOD_LABEL, OPERATION_DECISION_LABEL, SERVICE_TYPES, SERVICE_TYPE_LABEL,
  decisionOptions, hasLevel1, listState, statusLabel, type Method, type ProviderStatus, type RegisterRow, type Suggestion,
} from "@/lib/providers/labels";
import { addDocument, addService, voidDocument } from "../../actions";
import { addFinding, extendInterval, reportTraffic } from "../../audit-actions";
import { AuditTable } from "../../audit-table";
import { Field, FileField, Grid, Panel, Select, Text } from "../../fields";
import { FindingCards, PROVIDER_FINDING_COLUMNS, type ProviderFinding } from "../../finding-cards";
import { ProviderForm } from "../../provider-form";
import { ServiceFields } from "../../service-fields";
import { requireFull } from "../../session";
import { ProviderShell } from "../../shell";
import { DecisionForm, OperationForm, RejectForm } from "./decision-form";
import { GeneralTab, type Check, type Feedback, type Incident, type Report } from "./general-tab";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TABS = [["genel", "Genel"], ["denetimler", "Denetimler"], ["bulgular", "Bulgular"], ["belgeler", "Belgeler"], ["gecmis", "Statü geçmişi"]] as const;

type Event = {
  id: string; old_status: ProviderStatus | null; new_status: ProviderStatus | null; decided_as: string; note: string; article: string; follow_up_on: string | null;
  evaluation_method: Method | null; evaluated_on: string | null; report_no: string | null; document_id: string | null; operation_impact: boolean | null;
  impact_note: string | null; operation_decision: string | null; created_at: string; by: { full_name: string } | null;
};
type Doc = { id: string; type: string; revision: string | null; document_date: string | null; file_name: string; state: string; void_reason: string | null };
type Rejection = { reason_key: string; reason: string; note: string; created_at: string };
type Props = { params: Promise<{ id: string }>; searchParams: Promise<Record<string, string | string[] | undefined>> };

const day = (ts: string) => new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(ts));

async function CompanyContent({ params, searchParams }: Props) {
  const { supabase, userId, isDirector, isAccountable } = await requireFull();
  const [{ id }, q] = await Promise.all([params, searchParams]);
  if (!UUID.test(id)) notFound();
  const { data: rows, error } = await supabase.from("provider_register").select("*").eq("provider_id", id).order("service_type").returns<RegisterRow[]>();
  if (error) {
    console.error("provider_register sorgusu başarısız:", error.message);
    return <p className="text-red-700">Firma yüklenemedi, sayfayı yenileyin.</p>;
  }
  if (!rows || rows.length === 0) notFound();
  const row = rows.find((r) => r.id === q.hizmet) ?? rows.find((r) => r.status !== "cikarildi") ?? rows[0];
  const tab = TABS.find(([k]) => k === q.sekme)?.[0] ?? "genel";

  const [checks, reports, feedback, docs, events, audits, findings, incidents, answers, suggestions, openReasons] = await Promise.all([
    supabase.from("provider_approval_checks").select("id, approval_id, method, valid, checked_on, note, document_id, approval:provider_approvals!inner(service_id)")
      .eq("approval.service_id", row.id).order("seq", { ascending: false }).returns<Check[]>(),
    supabase.from("provider_reports").select("*").eq("service_id", row.id).order("report_date", { ascending: false }).returns<Report[]>(),
    supabase.from("provider_feedback").select("*").eq("service_id", row.id).order("occurred_on", { ascending: false }).returns<Feedback[]>(),
    supabase.from("provider_documents").select("id, type, revision, document_date, file_name, state, void_reason").eq("service_id", row.id).order("created_at", { ascending: false }).returns<Doc[]>(),
    supabase.from("provider_status_events").select("*, by:profiles!provider_status_events_decided_by_fkey(full_name)").eq("service_id", row.id).order("seq", { ascending: false }).returns<Event[]>(),
    supabase.from("audits_status").select(AUDIT_ROW_COLUMNS).eq("provider_service_id", row.id).order("planned_date", { ascending: false }).returns<AuditRow[]>(),
    supabase.from("findings_status").select(PROVIDER_FINDING_COLUMNS).eq("provider_service_id", row.id).order("number", { ascending: false }).returns<ProviderFinding[]>(),
    supabase.from("provider_incidents").select("*").eq("service_id", row.id).order("occurred_on", { ascending: false }).returns<Incident[]>(),
    supabase.from("provider_reason_answers").select("reason_key, reason, note, created_at").eq("service_id", row.id).eq("answer", "ret").order("created_at", { ascending: false }).returns<Rejection[]>(),
    supabase.rpc("provider_suggestions", { p_service: row.id }).returns<Suggestion[]>(),
    supabase.rpc("provider_open_reasons", { p_service: row.id }).returns<Suggestion["reasons"]>(),
  ]);
  const failed = [checks, reports, feedback, docs, events, audits, findings, incidents, answers, suggestions, openReasons].find((r) => r.error);
  if (failed?.error) {
    console.error("firma sayfası sorgusu başarısız:", failed.error.message);
    return <p className="text-red-700">Firma yüklenemedi, sayfayı yenileyin.</p>;
  }

  const today = istanbulToday();
  const auditRows = audits.data ?? [];
  const reported = auditRows.filter((a) => a.status === "raporlandi").sort((a, b) => b.performed_on!.localeCompare(a.performed_on!));
  const state = listState(row);
  const options = decisionOptions(row);
  const suggestion = Array.isArray(suggestions.data) ? suggestions.data[0] : undefined;
  const reasons = Array.isArray(openReasons.data) ? openReasons.data : [];
  // Önerinin nedenleri başlığın altındadır; öneri doğurmayan nedenler ayrıca gösterilir, karar hepsini yanıtlar.
  const others = reasons.filter((r) => !suggestion?.reasons.some((s) => s.key === r.key));
  const overdue = (findings.data ?? []).some((f) => f.level === "seviye_2" && f.status !== "kapandi" && f.due_date !== null && f.due_date < today);
  const canEdit = row.status !== "cikarildi" && (isDirector || row.manager_id === userId);
  const url = (service: string, key: string) => `/saglayicilar/firmalar/${id}?hizmet=${service}&sekme=${key}`;
  const base = { providerId: row.provider_id, serviceId: row.id, lastEventId: row.last_event_id };

  return (
    <div className="space-y-6">
      <header className="space-y-2 text-sm">
        <h2 className="text-xl font-semibold">{row.name}</h2>
        <p className="text-slate-600">{row.country}, {row.city}</p>
        <ul className="flex flex-wrap gap-2">
          {rows.map((r) => (
            <li key={r.id}><Link href={url(r.id, tab)} aria-current={r.id === row.id ? "true" : undefined} className={`inline-block rounded border px-3 py-2 ${r.id === row.id ? "border-slate-900 font-medium" : ""}`}>{SERVICE_TYPE_LABEL[r.service_type]}{r.station && `, ${r.station}`}{r.status === "cikarildi" && " (eski)"}</Link></li>
          ))}
        </ul>
        <p><b>{state.label}</b>{state.reason && `: ${state.reason.replace(/[.\s]+$/, "")}`}. F-QM-010 statüsü: {statusLabel(row.status)}{row.status_on && ` (${formatDate(row.status_on)})`}{row.follow_up_on && `, takip tarihi ${formatDate(row.follow_up_on)}`}</p>
      </header>

      {isAccountable && row.awaits_operation_decision && (
        <section className="rounded border-2 border-amber-700 p-4">
          <h3 className="mb-1 font-semibold">Operasyon nasıl sürsün?</h3>
          <p className="text-sm">Direktör&apos;ün kararı yürürlüktedir: {events.data?.[0]?.note}</p>
          <p className="mb-3 text-sm">Operasyona etkisi: {events.data?.[0]?.impact_note}</p>
          <OperationForm key={row.last_event_id} {...base} suspended={row.status === "askida"} />
          <p className="mt-2 text-xs text-slate-600">P-QM-013 5.10(2)</p>
        </section>
      )}
      {isDirector && options.length > 0 && (
        <details id="karar" className="scroll-mt-4 rounded border-2 border-slate-900 p-4" open={!row.status || suggestion !== undefined}>
          <summary className="cursor-pointer font-semibold">{suggestion?.question ?? (row.status ? "Statü kararı ver" : "Onaylı listeye alınsın mı?")}</summary>
          {suggestion && <ul className="mt-3 list-disc space-y-1 pl-5 text-sm">{suggestion.reasons.map((r) => <li key={r.key}>{r.reason} <span className="text-slate-600">({r.article})</span></li>)}</ul>}
          {others.length > 0 && <div className="mt-3 text-sm"><p>{suggestion ? "Kararınız şu nedenleri de yanıtlar:" : "Kararınız şu nedenleri yanıtlar:"}</p><ul className="list-disc space-y-1 pl-5">{others.map((r) => <li key={r.key}>{r.reason} <span className="text-slate-600">({r.article})</span></li>)}</ul></div>}
          <div className="mt-3">{hasLevel1(row.blocks) && <p className="mb-3 text-slate-700">Açık Seviye 1 bulgu kapanmadan hizmeti sürdüren veya açan karar verilemez.</p>}<DecisionForm key={`${row.id}:${row.last_event_id}:${reasons.map((r) => r.key).join()}`} {...base} suggestion={suggestion} seen={reasons.map((r) => r.key)} overdue={overdue} options={options} audits={reported.map((a) => ({ id: a.id, number: a.number, method: a.method, performed_on: a.performed_on! }))} /></div>
          {suggestion?.rejectable && <div className="mt-3"><Panel title="Öneriyi kabul etmiyorum"><RejectForm serviceId={row.id} suggestion={suggestion} /></Panel></div>}
          <p className="mt-2 text-xs text-slate-600">P-QM-013 5.3 ve 5.10. Karar sizindir; sistem statüyü değiştirmez.</p>
        </details>
      )}

      <nav aria-label="Firma bilgileri" className="flex gap-4 border-b text-sm">
        {TABS.map(([k, label]) => <Link key={k} href={url(row.id, k)} aria-current={tab === k ? "page" : undefined} className={`py-2 ${tab === k ? "border-b-2 border-slate-900 font-medium" : ""}`}>{label}</Link>)}
      </nav>

      {tab === "genel" && (
        <>
          <GeneralTab row={row} checks={checks.data ?? []} reports={reports.data ?? []} feedback={feedback.data ?? []} incidents={incidents.data ?? []} isDirector={isDirector} canEdit={canEdit} />
          {isDirector && (
            <Panel title="Bu firmaya başka hizmet ekle">
              <ProviderForm action={addService} submitLabel="Aday olarak kaydet"><input type="hidden" name="provider_id" value={row.provider_id} /><ServiceFields types={[...SERVICE_TYPES]} /></ProviderForm>
            </Panel>
          )}
        </>
      )}

      {tab === "denetimler" && (
        <div className="space-y-4 text-sm">
          <p>Sonraki denetim en geç: <b>{formatDate(row.next_evaluation_on)}</b>{row.interval_extended && " (24 aya uzatıldı)"}</p>
          {isDirector && planPurposes(row).length > 0 && <p><Link href={`/saglayicilar/takvim?planla=${row.id}#planla`} className="inline-block rounded bg-slate-900 px-3 py-2 text-white">Denetim planla</Link></p>}
          <AuditTable rows={auditRows} today={today} empty="Bu hizmet için denetim yok." />
          {isDirector && row.status === "onayli" && row.approval_state === "otorite_onayli" && reported.length > 0 && !row.interval_extended && (
            <Panel title="Denetim aralığını 24 aya uzat">
              <ProviderForm action={extendInterval} submitLabel="Aralığı uzat" okText="Aralık uzatıldı, Sorumlu Müdür bilgilendirildi.">
                <input type="hidden" name="service_id" value={row.id} />
                <p>Son denetimde Seviye 1 bulgu ve bugün açık bulgu olmamalıdır (P-QM-007 5.3(3)).</p>
                <label className="flex items-center gap-2 py-1"><input type="checkbox" name="low_risk" required />Riskin düşük olduğunu değerlendirdim</label>
                <Text label="Gerekçe" name="reason" required />
              </ProviderForm>
            </Panel>
          )}
          {canEdit && row.tier === 3 && (
            <Panel title="Uçuş sayısı 12 ayda 4'e ulaştı">
              <ProviderForm action={reportTraffic} submitLabel="Direktör'e bildir" okText="Kademe 2 değerlendirme işi açıldı.">
                <input type="hidden" name="service_id" value={row.id} /><Text label="Uçuş sayısı ve dönemi" name="note" required />
              </ProviderForm>
            </Panel>
          )}
        </div>
      )}

      {tab === "bulgular" && (
        <div className="space-y-4">
          <FindingCards supabase={supabase} findings={findings.data ?? []} isDirector={isDirector} today={today} empty="Bu hizmette bulgu yok." />
          {isDirector && row.status !== "cikarildi" && (
            <Panel title="Denetim dışında bulgu aç">
              <ProviderForm action={addFinding} submitLabel="Bulguyu aç" okText="Bulgu açıldı.">
                <input type="hidden" name="service_id" value={row.id} />
                <Select label="Seviye" name="level" options={[["seviye_1", "Seviye 1"], ["seviye_2", "Seviye 2"], ["gozlem", "Gözlem"]]} empty="Seçin" required />
                <Field label="Başlık" name="title" maxLength={200} required />
                <Text label="Açıklama ve kanıt" name="description" required />
              </ProviderForm>
            </Panel>
          )}
        </div>
      )}

      {tab === "belgeler" && (
        <div className="space-y-4 text-sm">
          {reported.length > 0 && <ul className="space-y-2">{reported.map((a) => <li key={a.id} className="rounded border p-3"><Link href={`/denetim/${a.id}/rapor`} className="underline">{a.number}</Link> Denetim raporu, {formatDate(a.performed_on)}</li>)}</ul>}
          {(docs.data ?? []).length === 0 && reported.length === 0 && <p className="text-slate-600">Belge yok.</p>}
          <ul className="space-y-2">
            {(docs.data ?? []).map((d) => (
              <li key={d.id} className="space-y-2 rounded border p-3">
                <p><a href={`/saglayicilar/belge/${d.id}`} className="break-all underline">{d.file_name}</a> {DOCUMENT_TYPE_LABEL[d.type] ?? d.type}{d.revision && `, revizyon ${d.revision}`}{d.document_date && `, ${formatDate(d.document_date)}`} <span className="text-slate-600">({DOCUMENT_STATE_LABEL[d.state]}{d.void_reason && `: ${d.void_reason}`})</span></p>
                {isDirector && d.state !== "hatali" && (
                  <Panel title="Hatalı yükleme olarak işaretle">
                    <ProviderForm action={voidDocument} submitLabel="İşaretle"><input type="hidden" name="document_id" value={d.id} /><Field label="Gerekçe" name="reason" required /></ProviderForm>
                  </Panel>
                )}
              </li>
            ))}
          </ul>
          {canEdit && (
            <Panel title="Belge ekle">
              <ProviderForm action={addDocument} providerId={row.provider_id} submitLabel="Belgeyi kaydet" okText="Belge kaydedildi.">
                <input type="hidden" name="service_id" value={row.id} />
                <Grid>
                  <Select label="Tür" name="type" options={FREE_DOCUMENT_TYPES.map((t) => [t, DOCUMENT_TYPE_LABEL[t]] as const)} empty="Seçin" required />
                  <Field label="Revizyon" name="belge_revision" />
                  <Field label="Belge tarihi" name="belge_date" type="date" />
                  <Field label="Geçerlilik sonu" name="belge_valid_until" type="date" />
                  <FileField label="Dosya" name="belge" required />
                </Grid>
                <p className="text-xs text-slate-600">Onay, sözleşme, rapor ve F-FO-024 belgeleri Genel sekmesindeki kendi formundan eklenir.</p>
              </ProviderForm>
            </Panel>
          )}
        </div>
      )}

      {tab === "gecmis" && (
        <ol className="space-y-3 text-sm">
          {(events.data ?? []).length === 0 && <li className="text-slate-600">Henüz karar yok.</li>}
          {(events.data ?? []).map((e) => (
            <li key={e.id} className="rounded border p-3">
              <p><b>{day(e.created_at)}</b> {statusLabel(e.old_status)} → {statusLabel(e.new_status)}{e.operation_decision && `, ${OPERATION_DECISION_LABEL[e.operation_decision]}`}</p>
              <p>{e.note}</p>
              {e.evaluation_method && <p>Değerlendirme: {METHOD_LABEL[e.evaluation_method]}, {formatDate(e.evaluated_on)}{e.report_no && `, ${e.report_no}`}</p>}
              {e.follow_up_on && <p>Takip tarihi: {formatDate(e.follow_up_on)}</p>}
              {e.operation_impact !== null && <p>Operasyona etki: {e.operation_impact ? `var, ${e.impact_note}` : "yok"}</p>}
              <p className="text-slate-600">{e.decided_as === "direktor" ? "Emniyet ve Uyumluluk İzleme Direktörü" : "Sorumlu Müdür"}: {e.by?.full_name ?? "-"}, {e.article} {e.document_id && <a href={`/saglayicilar/belge/${e.document_id}`} className="underline">Belge</a>}</p>
            </li>
          ))}
          {(answers.data ?? []).map((a) => (
            <li key={a.reason_key} className="rounded border p-3">
              <p><b>{day(a.created_at)}</b> Öneri kabul edilmedi: {a.reason}</p>
              <p>{a.note}</p>
            </li>
          ))}
        </ol>
      )}
    </div>
  );
}

export default function CompanyPage(props: Props) {
  return <ProviderShell title="Firma"><CompanyContent {...props} /></ProviderShell>;
}
