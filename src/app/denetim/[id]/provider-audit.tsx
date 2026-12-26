import Link from "next/link";
import type { SupabaseClient } from "@supabase/supabase-js";
import { RefBadges, auditRefs } from "@/components/ref-badges";
import { EVIDENCE_BUCKET, formatBytes } from "@/lib/audits/evidence";
import { AUDIT_STATUS_LABEL, CHECKLIST_RESULT_LABEL, type ChecklistResult } from "@/lib/audits/labels";
import { LEVEL_LABEL, type Level } from "@/lib/findings/labels";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { CANCEL_LABEL, PURPOSE_LABEL, UNSCHEDULED_LABEL, answerSummary, auditOutcome, auditPhase, bySection, type AuditRow, type ReportData } from "@/lib/providers/audits";
import { APPROVAL_STATE_LABEL, METHOD_LABEL, SERVICE_TYPE_LABEL, type ServiceType } from "@/lib/providers/labels";
import { addObservation, addQuestion, addQuestionnaire, approveReport, returnReport, reviseReport, startAudit, submitReport } from "@/app/saglayicilar/audit-actions";
import { auditorsFor } from "@/app/saglayicilar/auditors";
import { Field, FileField, Panel, Text } from "@/app/saglayicilar/fields";
import { ProviderForm } from "@/app/saglayicilar/provider-form";
import { ChangeForm } from "@/app/saglayicilar/takvim/plan-form";
import { EvidenceUpload } from "./evidence-upload";
import { ProviderChecklist } from "./provider-checklist";
import { ReportFields } from "./report-fields";

export type ProviderAuditRow = AuditRow & {
  area_id: string; area_code: string; reschedule_reason: string | null; unscheduled_reason: string | null; started_at: string | null; report_summary: string | null;
  report_data: ReportData; report_due_on: string | null; report_return_note: string | null; report_approved_by: string | null; cancel_code: string | null; cancel_reason: string | null;
};
type Provider = {
  service_id: string; provider_id: string; name: string; country: string; city: string; station: string | null; service_type: ServiceType; scope: string;
  approval_state: keyof typeof APPROVAL_STATE_LABEL; tier: number;
};
type Item = {
  id: string; updated_at: string; sort_order: number; question: string; section: string | null; basis: string | null; checkpoints: string | null; evidence_hint: string | null;
  result: ChecklistResult | null; evidence_note: string | null; proposed_level: Level | null; finding_id: string | null;
  refs: { sort_order: number; note: string | null; requirement: { ref: string; revision: { regulation: { code: string } } } | null }[];
  files: { id: string; file_name: string; storage_path: string; size_bytes: number | null }[];
};
type Finding = { id: string; number: string; level: Level; title: string };

const REQUIREMENT = "requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code)))";
const day = (ts: string) => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date(ts));

/** Sağlayıcı denetiminin sayfası: plan, kontrol listesi, rapor ve onay aynı adreste sırayla açılır. */
export async function ProviderAudit({ supabase, audit: a, userId }: { supabase: SupabaseClient; audit: ProviderAuditRow; userId: string }) {
  const today = istanbulToday();
  const [provider, items, findings, docs, director, area, revisions, toEvaluate] = await Promise.all([
    supabase.rpc("audit_provider", { p_audit: a.id }).maybeSingle<Provider>(),
    supabase.from("audit_checklist_items")
      .select(`id, sort_order, question, section, basis, checkpoints, evidence_hint, result, evidence_note, proposed_level, finding_id, updated_at, files:audit_evidence_files(id, file_name, storage_path, size_bytes), refs:audit_checklist_item_refs(sort_order, note, ${REQUIREMENT})`)
      .eq("audit_id", a.id).order("sort_order").returns<Item[]>(),
    supabase.from("findings").select("id, number, level, title").eq("audit_id", a.id).order("number").returns<Finding[]>(),
    supabase.from("provider_documents").select("id, file_name").eq("audit_id", a.id).eq("type", "f_qm_012").eq("state", "guncel").returns<{ id: string; file_name: string }[]>(),
    supabase.rpc("has_role", { r: "compliance_manager" }),
    supabase.from("audit_areas").select("manager_id").eq("id", a.area_id).maybeSingle<{ manager_id: string }>(),
    supabase.from("audit_report_revisions").select("id, revision, reason, approved_at").eq("audit_id", a.id).order("revision").returns<{ id: string; revision: number; reason: string | null; approved_at: string }[]>(),
    supabase.from("findings_status").select("id, number, title, effectiveness_due_on").eq("provider_service_id", a.provider_service_id)
      .not("effectiveness_due_on", "is", null).is("effectiveness_result", null).order("number").returns<{ id: string; number: string; title: string; effectiveness_due_on: string }[]>(),
  ]);
  const failed = [provider, items, findings, docs, director, area, revisions, toEvaluate].find((r) => r.error);
  if (failed?.error || !provider.data) {
    console.error("sağlayıcı denetimi sorgusu başarısız:", failed?.error?.message);
    return <p className="text-red-700">Denetim yüklenemedi, sayfayı yenileyin.</p>;
  }
  const p = provider.data;
  const isDirector = director.data === true;
  const canRun = isDirector || a.lead_auditor_id === userId;
  const rows = items.data ?? [];
  const paths = rows.flatMap((i) => i.files.map((f) => f.storage_path));
  const { data: signed } = paths.length ? await supabase.storage.from(EVIDENCE_BUCKET).createSignedUrls(paths, 3600) : { data: [] };
  const urlOf = new Map((signed ?? []).map((s) => [s.path, s.signedUrl]));
  const change = isDirector && a.status === "planlandi"
    ? await Promise.all([
        auditorsFor(supabase, a.area_code, area.data?.manager_id ?? ""),
        supabase.rpc("provider_audit_method_error", { p_service: a.provider_service_id, p_purpose: a.purpose, p_method: "yazili" }),
      ])
    : null;
  const s = answerSummary(rows.map((i) => ({ result: i.result, note: i.evidence_note, files: i.files.length })));

  const extra = (i: Item, upload: boolean) => (
    <div className="mt-2 text-xs">
      {i.basis ? <p className="text-slate-700">Dayanak: {i.basis}</p> : <RefBadges refs={auditRefs(i.refs)} />}
      {(i.checkpoints || i.evidence_hint) && (
        <details><summary className="cursor-pointer py-1 text-slate-600">Kontrol noktaları ve beklenen kanıt</summary>
          {i.checkpoints && <p>{i.checkpoints}</p>}{i.evidence_hint && <p>Kanıt: {i.evidence_hint}</p>}
        </details>
      )}
      {i.files.map((f) => <p key={f.id}>{urlOf.get(f.storage_path) ? <a href={urlOf.get(f.storage_path)!} target="_blank" rel="noopener noreferrer" className="break-all underline">{f.file_name}</a> : f.file_name} ({formatBytes(f.size_bytes)})</p>)}
      {upload && <EvidenceUpload auditId={a.id} itemId={i.id} />}
    </div>
  );

  return (
    <div className="space-y-6 text-sm">
      <p><Link href="/saglayicilar/denetimler" className="hover:underline">← Tedarikçi denetimleri</Link></p>
      <header>
        <h1 className="text-2xl font-semibold">{a.number} {p.name}</h1>
        <p>{PURPOSE_LABEL[a.purpose]}, {METHOD_LABEL[a.method].toLocaleLowerCase("tr")}. <b>{auditPhase(a, today) === "gecikti" ? "Gecikti" : AUDIT_STATUS_LABEL[a.status]}</b></p>
      </header>
      <dl className="grid gap-x-4 gap-y-2 rounded border p-4 sm:grid-cols-[11rem_1fr]">
        {([
          ["Hizmet", `${SERVICE_TYPE_LABEL[p.service_type]}${p.station ? `, ${p.station}` : ""}: ${p.scope}`],
          ["Yer", `${p.country}, ${p.city}`],
          ["Onay durumu", APPROVAL_STATE_LABEL[p.approval_state]],
          ["Baş denetçi", a.lead_auditor_name],
          ["Planlanan gün", `${formatDate(a.planned_date)}${a.planned_date !== a.original_planned_date ? ` (ilk plan ${formatDate(a.original_planned_date)}; gerekçe: ${a.reschedule_reason})` : ""}`],
          ...(a.unscheduled_reason ? [["Plansız nedeni", UNSCHEDULED_LABEL[a.unscheduled_reason]]] : []),
          ...(a.performed_on ? [["Yapıldığı gün", formatDate(a.performed_on)]] : []),
          ...(a.cancel_code ? [["İptal", `${CANCEL_LABEL[a.cancel_code]}: ${a.cancel_reason}`]] : []),
        ] as [string, string][]).map(([k, v]) => <div key={k} className="contents"><dt className="text-slate-600">{k}</dt><dd>{v}</dd></div>)}
      </dl>

      {a.status === "planlandi" && (
        <section className="space-y-3">
          {canRun && (a.planned_date === today
            ? <ProviderForm action={startAudit} submitLabel="Denetimi başlat"><input type="hidden" name="audit_id" value={a.id} /></ProviderForm>
            : <p className="rounded bg-slate-100 p-3">Denetim planlandığı gün başlatılır. Başka gün yapılacaksa önce tarih değiştirilir.</p>)}
          {a.method === "yazili" && <p><a href="/saglayicilar/form/f-qm-012" className="underline">Firmaya gönderilecek boş F-QM-012&apos;yi indir</a></p>}
          {change && <ChangeForm audit={a} auditors={change[0]} writtenError={change[1].error ? "Kural okunamadı, sayfayı yenileyin" : (change[1].data as string | null)} today={today} />}
        </section>
      )}

      {(toEvaluate.data ?? []).length > 0 && (a.purpose === "ilk" || a.purpose === "periyodik") && a.status !== "iptal" && (
        <section className="rounded border p-4">
          <h2 className="mb-2 font-semibold">Bu denetimde etkinliği değerlendirilecek bulgular</h2>
          <ul>{toEvaluate.data!.map((f) => <li key={f.id}><Link href={`/bulgular/${f.id}`} className="underline">{f.number}</Link> {f.title} (en geç {formatDate(f.effectiveness_due_on)})</li>)}</ul>
        </section>
      )}

      {a.status === "yurutuluyor" && canRun && a.method === "yazili" && (
        <section className="rounded border p-4">
          <h2 className="mb-2 font-semibold">Firmanın doldurduğu F-QM-012</h2>
          {(docs.data ?? []).map((d) => <p key={d.id} className="mb-2"><a href={`/saglayicilar/belge/${d.id}`} className="break-all underline">{d.file_name}</a></p>)}
          <ProviderForm action={addQuestionnaire} providerId={p.provider_id} submitLabel="Formu ekle" okText="Form eklendi.">
            <input type="hidden" name="audit_id" value={a.id} /><FileField label="Dosya" name="belge" required />
          </ProviderForm>
        </section>
      )}

      {a.status === "yurutuluyor" && canRun && (
        <>
          <ProviderChecklist key={a.id} auditId={a.id} startedOn={day(a.started_at!)} today={today}
            items={rows.map((i) => ({ id: i.id, updated_at: i.updated_at, sort_order: i.sort_order, section: i.section, question: i.question, result: i.result, evidence_note: i.evidence_note, proposed_level: i.proposed_level, finding_id: i.finding_id, extra: extra(i, true) }))} />
          <Panel title="Ek soru ekle">
            <ProviderForm action={addQuestion} submitLabel="Soruyu listeye ekle" okText="Soru listenin sonuna eklendi.">
              <input type="hidden" name="audit_id" value={a.id} /><Text label="Soru" name="question" required /><Field label="Dayanak (mevzuat maddesi, prosedür veya sözleşme)" name="basis" maxLength={300} required />
            </ProviderForm>
          </Panel>
          <Panel title="Gözlem ekle">
            <ProviderForm action={addObservation} submitLabel="Gözlemi kaydet" okText="Gözlem kaydedildi.">
              <input type="hidden" name="audit_id" value={a.id} /><Field label="Başlık" name="title" maxLength={200} required /><Text label="Açıklama" name="description" required />
            </ProviderForm>
          </Panel>
        </>
      )}

      {(findings.data ?? []).length > 0 && (
        <section>
          <h2 className="mb-2 text-lg font-semibold">Bulgular</h2>
          <ul className="space-y-1">{findings.data!.map((f) => <li key={f.id}><Link href={`/bulgular/${f.id}`} className="underline">{f.number}</Link> {LEVEL_LABEL[f.level]}: {f.title}</li>)}</ul>
        </section>
      )}

      {rows.length > 0 && !(a.status === "yurutuluyor" && canRun) && (
        <section>
          <h2 className="mb-2 text-lg font-semibold">Sonuç: {a.status === "yurutuluyor" ? "denetim sürüyor" : auditOutcome((findings.data ?? []).map((f) => f.level))}</h2>
          <p>{s.total} madde: {s.uygun} uygun, {s.uygunsuz} uygun değil, {s.uygulanmaz} uygulanamaz, {s.sorulmadi} sorulmadı. Kanıtı yazılmamış uygun madde: {s.kanitsiz}.</p>
          <details className="mt-2"><summary className="cursor-pointer py-1">Kontrol listesini göster</summary>
            {bySection(rows).map((g) => (
              <div key={g.items[0].id} className="mt-3">
                {g.title && <h3 className="font-semibold">{g.title}</h3>}
                <ol className="mt-2 space-y-2">
                  {g.items.map((i) => (
                    <li key={i.id} className="rounded border p-3"><p className="font-medium">{i.sort_order}. {i.question}</p>
                      <p>{i.result === "uygunsuz" ? "Uygun değil" : i.result ? CHECKLIST_RESULT_LABEL[i.result] : "Yanıtsız"}{i.evidence_note && `: ${i.evidence_note}`}</p>{extra(i, false)}</li>
                  ))}
                </ol>
              </div>
            ))}
          </details>
        </section>
      )}

      {a.status === "tamamlandi" && canRun && (
        <section className="rounded border-2 border-slate-900 p-4">
          <h2 className="mb-2 text-lg font-semibold">Denetim raporu (F-QM-013)</h2>
          <p className="mb-3">Son gönderim günü: <b>{formatDate(a.report_due_on)}</b></p>
          {a.report_return_note && <p role="alert" className="mb-3 rounded bg-amber-100 p-3 text-amber-950">Direktör iade etti: {a.report_return_note}</p>}
          <ProviderForm action={submitReport} submitLabel="Onaya gönder"><input type="hidden" name="audit_id" value={a.id} /><ReportFields data={a.report_data} summary={a.report_summary} /></ProviderForm>
        </section>
      )}

      {a.status === "onay_bekliyor" && isDirector && (
        <section className="space-y-3 rounded border-2 border-slate-900 p-4">
          <h2 className="text-lg font-semibold">Rapor onayınızı bekliyor</h2>
          <p className="whitespace-pre-line">{a.report_summary}</p>
          <p><Link href={`/denetim/${a.id}/rapor`} className="underline">Raporun tamamını oku</Link></p>
          {a.lead_auditor_id === userId && <p className="rounded bg-amber-100 p-3 text-amber-950">Baş denetçi de sizsiniz. Raporda denetçi ile onaylayanın aynı kişi olduğu yazılır.</p>}
          <ProviderForm action={approveReport} submitLabel="Raporu onayla"><input type="hidden" name="audit_id" value={a.id} /></ProviderForm>
          <Panel title="Düzeltilmesi için iade et">
            <ProviderForm action={returnReport} submitLabel="İade et"><input type="hidden" name="audit_id" value={a.id} /><Text label="Gerekçe" name="note" required /></ProviderForm>
          </Panel>
        </section>
      )}

      {a.status === "raporlandi" && (
        <section className="space-y-3">
          <h2 className="text-lg font-semibold">Onaylı rapor</h2>
          <ul>{(revisions.data ?? []).map((r) => <li key={r.id}><Link href={`/denetim/${a.id}/rapor?rev=${r.revision}`} className="underline">Revizyon {r.revision}</Link>, {formatDate(day(r.approved_at))}{r.reason && `: ${r.reason}`}</li>)}</ul>
          {isDirector && (
            <>
              <p><Link href={`/saglayicilar/firmalar/${p.provider_id}?hizmet=${p.service_id}`} className="underline">Firmanın statü kararına git</Link></p>
              <Panel title="Raporu düzelt (yeni revizyon)">
                <ProviderForm action={reviseReport} submitLabel="Yeni revizyonu onayla">
                  <input type="hidden" name="audit_id" value={a.id} /><Text label="Düzeltme gerekçesi" name="reason" required /><ReportFields data={a.report_data} summary={a.report_summary} />
                </ProviderForm>
              </Panel>
            </>
          )}
        </section>
      )}
    </div>
  );
}
