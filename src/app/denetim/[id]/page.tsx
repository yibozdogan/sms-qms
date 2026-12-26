import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { ActionForm } from "@/app/bulgular/action-form";
import { RefBadges, auditRefs } from "@/components/ref-badges";
import { EVIDENCE_BUCKET, formatBytes } from "@/lib/audits/evidence";
import { EvidenceUpload } from "./evidence-upload";
import { ProviderAudit, type ProviderAuditRow } from "./provider-audit";
import {
  AUDIT_STATUS_LABEL, AUDIT_TYPE_LABEL, CHECKLIST_RESULTS, CHECKLIST_RESULT_LABEL, findingFormUrl, latestReschedule, needsFinding, reportBlockers,
  type AuditStatus, type AuditType, type ChecklistResult,
} from "@/lib/audits/labels";
import { answerItem, cancelAudit, changeLead, reportAudit, rescheduleAudit, startAudit } from "../actions";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const INPUT = "rounded border px-2 py-1";
const BTN = "rounded bg-slate-900 px-3 py-1 text-white";
const BTN2 = "rounded border px-3 py-1";

type Audit = {
  id: string; provider_service_id: string | null; number: string; title: string; type: AuditType; status: AuditStatus; planned_date: string; original_planned_date: string;
  reschedule_reason: string | null; lead_auditor_id: string; lead_auditor_name: string; area_id: string; area_code: string; area_name: string;
  program_title: string | null; started_at: string | null; reported_at: string | null; report_summary: string | null; cancel_reason: string | null;
};
type Item = {
  id: string; sort_order: number; question: string; result: ChecklistResult | null; evidence_note: string | null; finding_id: string | null;
  requirement: { ref: string; revision: { regulation: { code: string } } } | null;
  section: string | null; checkpoints: string | null; evidence_hint: string | null;
  refs: { sort_order: number; note: string | null; requirement: { ref: string; revision: { regulation: { code: string } } } | null }[];
};

function dateTime(ts: string | null): string {
  if (!ts) return "-";
  return new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(ts));
}

async function AuditContent({ params }: { params: Promise<{ id: string }> }) {
  await io();
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: a, error }, { data: items }, { data: findings }, { data: isCm }, { data: auths }] = await Promise.all([
    supabase.from("audits_status").select("*").eq("id", id).maybeSingle<Audit>(),
    supabase.from("audit_checklist_items")
      .select("id, sort_order, question, result, evidence_note, finding_id, section, checkpoints, evidence_hint, requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code))), refs:audit_checklist_item_refs(sort_order, note, requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code))))")
      .eq("audit_id", id).order("sort_order").returns<Item[]>(),
    supabase.from("findings").select("id, number, level, title").eq("audit_id", id).order("number"),
    supabase.rpc("is_cm_editor"),
    supabase.from("auditor_authorizations").select("auditor_id, auditor:profiles!auditor_authorizations_auditor_id_fkey(full_name)").eq("active", true),
  ]);
  if (error) {
    console.error("denetim sorgusu başarısız:", error.message);
    return <p className="text-red-700">Denetim yüklenemedi.</p>;
  }
  if (!a) notFound();
  if (a.provider_service_id) return <ProviderAudit supabase={supabase} audit={a as unknown as ProviderAuditRow} userId={user.id} />;

  // Seviye 2 bulguların etkinliği sahanın sonraki planlı denetiminde değerlendirilir (P-QM-003 5.10).
  const { data: toEvaluate } = a.type === "planli" && a.status !== "iptal"
    ? await supabase.from("findings_status").select("id, number, title, effectiveness_due_on")
        .eq("area_code", a.area_code).eq("level", "seviye_2").not("effectiveness_due_on", "is", null).is("effectiveness_result", null).order("number")
    : { data: [] };

  const isLead = a.lead_auditor_id === user.id;
  const canRun = isLead || !!isCm;
  const findingNumber = new Map((findings ?? []).map((f) => [f.id, f.number]));
  const blockers = reportBlockers(items ?? []);
  // Kanıt dosyaları: kısa ömürlü imzalı bağlantılarla (kova özel).
  const itemIds = (items ?? []).map((i) => i.id);
  const { data: files } = itemIds.length
    ? await supabase.from("audit_evidence_files").select("id, item_id, storage_path, file_name, size_bytes").in("item_id", itemIds).order("created_at")
    : { data: [] as { id: string; item_id: string; storage_path: string; file_name: string; size_bytes: number | null }[] };
  const signed = (files ?? []).length
    ? (await supabase.storage.from(EVIDENCE_BUCKET).createSignedUrls((files ?? []).map((f) => f.storage_path), 3600)).data ?? []
    : [];
  const urlOf = new Map(signed.map((x) => [x.path, x.signedUrl]));

  return (
    <>
      <p className="mb-4 text-sm"><Link href="/denetim" className="hover:underline">← İç denetim programı</Link></p>
      <div className="mb-2 flex flex-wrap items-center gap-3">
        <h1 className="text-2xl font-semibold">{a.number}</h1>
        <span className="rounded bg-slate-100 px-2 py-0.5 text-sm">{AUDIT_STATUS_LABEL[a.status]}</span>
        <span className="text-sm text-slate-600">{AUDIT_TYPE_LABEL[a.type]}{a.program_title ? ` · ${a.program_title}` : ""}</span>
        {a.status !== "planlandi" && a.status !== "iptal" && (
          <Link href={`/denetim/${a.id}/rapor`} className="ml-auto rounded border px-3 py-1 text-sm">Rapor çıktısı (PDF)</Link>
        )}
      </div>
      <h2 className="mb-4 text-lg">{a.title}</h2>

      <section className="mb-6 rounded border p-4 text-sm">
        <dl className="grid grid-cols-[12rem_1fr] gap-x-4 gap-y-2">
          <dt className="text-slate-500">Saha</dt><dd>{a.area_code} — {a.area_name}</dd>
          <dt className="text-slate-500">Baş denetçi</dt><dd>{a.lead_auditor_name}</dd>
          <dt className="text-slate-500">Planlanan tarih</dt>
          <dd>
            {formatDate(a.planned_date)}
            {a.planned_date !== a.original_planned_date && ` (ilk plan ${formatDate(a.original_planned_date)}; gerekçe: ${a.reschedule_reason})`}
          </dd>
          {a.started_at && (<><dt className="text-slate-500">Başladı</dt><dd>{dateTime(a.started_at)}</dd></>)}
          {a.reported_at && (<><dt className="text-slate-500">Rapor</dt><dd className="whitespace-pre-line">{dateTime(a.reported_at)} · {a.report_summary}</dd></>)}
          {a.cancel_reason && (<><dt className="text-slate-500">İptal gerekçesi</dt><dd>{a.cancel_reason}</dd></>)}
        </dl>

        {a.status === "planlandi" && (
          <div className="mt-4 space-y-3 border-t pt-3">
            {canRun && (
              <ActionForm action={startAudit}>
                <input type="hidden" name="audit_id" value={a.id} />
                <button type="submit" className={BTN}>Denetimi başlat</button>
                <span className="ml-3 text-xs text-slate-500">Sahanın etkin kontrol formu bu denetime kopyalanır.</span>
              </ActionForm>
            )}
            {isCm && (
              <>
                <ActionForm action={rescheduleAudit} okText="Yeniden planlandı." className="flex flex-wrap items-end gap-3">
                  <input type="hidden" name="audit_id" value={a.id} />
                  <label className="flex flex-col gap-1">Yeni tarih
                    <input type="date" name="planned_date" className={INPUT} max={latestReschedule(a.original_planned_date)} required />
                  </label>
                  <label className="flex min-w-64 flex-1 flex-col gap-1">Gerekçe<input name="reason" className={INPUT} required /></label>
                  <button type="submit" className={BTN2}>Yeniden planla</button>
                  <span className="w-full text-xs text-slate-500">En geç {formatDate(latestReschedule(a.original_planned_date))} (ilk plandan 3 ay, 9(4)).</span>
                </ActionForm>
                <ActionForm action={changeLead} keepValues okText="Denetçi değişti." className="flex flex-wrap items-end gap-3">
                  <input type="hidden" name="audit_id" value={a.id} />
                  <label className="flex flex-col gap-1">Baş denetçi
                    <select name="lead_auditor_id" className={INPUT} defaultValue={a.lead_auditor_id}>
                      {[...new Map((auths ?? []).map((z) => [z.auditor_id, (z.auditor as unknown as { full_name: string } | null)?.full_name ?? "-"])).entries()]
                        .map(([pid, n]) => <option key={pid} value={pid}>{n}</option>)}
                    </select>
                  </label>
                  <button type="submit" className={BTN2}>Değiştir</button>
                </ActionForm>
                <ActionForm action={cancelAudit} className="flex flex-wrap items-end gap-3">
                  <input type="hidden" name="audit_id" value={a.id} />
                  <label className="flex min-w-64 flex-1 flex-col gap-1">İptal gerekçesi (sözleşme bitti, süreç kaldırıldı, mücbir sebep)
                    <input name="reason" className={INPUT} required />
                  </label>
                  <button type="submit" className={BTN2}>Denetimi iptal et</button>
                </ActionForm>
              </>
            )}
          </div>
        )}
      </section>

      {(toEvaluate ?? []).length > 0 && (
        <section className="mb-6 rounded border p-4 text-sm">
          <h2 className="mb-2 font-semibold">Bu denetimde etkinliği değerlendirilecek bulgular</h2>
          <ul className="space-y-1">
            {(toEvaluate ?? []).map((t) => (
              <li key={t.id}>
                <Link href={`/bulgular/${t.id}`} className="font-medium underline">{t.number}</Link> {t.title} (en geç {formatDate(t.effectiveness_due_on)})
              </li>
            ))}
          </ul>
        </section>
      )}

      {(items ?? []).length > 0 && (
        <section className="mb-6 text-sm">
          <h2 className="mb-2 text-lg font-semibold">Kontrol formu</h2>
          {a.status === "yurutuluyor" && canRun && (
            <p className="mb-2 text-xs text-slate-500">Uygunsuz veya Gözlem kaydettiğinizde bulgu formu kendiliğinden açılır.</p>
          )}
          <ol className="space-y-3">
            {(items ?? []).map((i) => {
              const refs = auditRefs(i.refs);
              const rowNeedsFinding = needsFinding(i.result, i.finding_id);
              return (
                <li key={i.id} id={`satir-${i.id}`} className="scroll-mt-4 rounded border p-3">
                  <div className="mb-2">
                    {i.section && <p className="text-xs text-slate-500">{i.section}</p>}
                    <p className="font-medium">{i.sort_order}. {i.question}</p>
                    <RefBadges refs={refs} />
                    {(i.checkpoints || i.evidence_hint) && (
                      <details className="mt-1 text-xs text-slate-700">
                        <summary className="cursor-pointer text-slate-500">Kontrol noktaları ve beklenen kanıt</summary>
                        {i.checkpoints && <p className="mt-1">{i.checkpoints}</p>}
                        {i.evidence_hint && <p className="mt-1"><span className="font-medium">Kanıt:</span> {i.evidence_hint}</p>}
                      </details>
                    )}
                  </div>
                  {a.status === "yurutuluyor" && canRun ? (
                    <ActionForm action={answerItem} keepValues okText="Kaydedildi." className="flex flex-wrap items-end gap-3">
                      <input type="hidden" name="audit_id" value={a.id} />
                      <input type="hidden" name="item_id" value={i.id} />
                      <label className="flex flex-col gap-1">Sonuç
                        <select name="result" className={INPUT} defaultValue={i.result ?? ""}>
                          <option value="">—</option>
                          {CHECKLIST_RESULTS.map((r) => <option key={r} value={r}>{CHECKLIST_RESULT_LABEL[r]}</option>)}
                        </select>
                      </label>
                      <label className="flex min-w-64 flex-1 flex-col gap-1">Kanıt / örneklem
                        <input name="evidence_note" className={INPUT} defaultValue={i.evidence_note ?? ""} />
                      </label>
                      <button type="submit" className={BTN2}>Kaydet</button>
                    </ActionForm>
                  ) : (
                    <p>{i.result ? CHECKLIST_RESULT_LABEL[i.result] : "Yanıtsız"}{i.evidence_note ? ` · ${i.evidence_note}` : ""}</p>
                  )}
                  {(files ?? []).some((f) => f.item_id === i.id) && (
                    <ul className="mt-2 space-y-0.5 text-xs">
                      {(files ?? []).filter((f) => f.item_id === i.id).map((f) => (
                        <li key={f.id}>
                          Kanıt dosyası:{" "}
                          {urlOf.get(f.storage_path)
                            ? <a href={urlOf.get(f.storage_path)!} target="_blank" rel="noopener noreferrer" className="underline">{f.file_name}</a>
                            : f.file_name}
                          {f.size_bytes != null && <span className="text-slate-500"> ({formatBytes(f.size_bytes)})</span>}
                        </li>
                      ))}
                    </ul>
                  )}
                  {a.status === "yurutuluyor" && canRun && <EvidenceUpload auditId={a.id} itemId={i.id} />}
                  {i.finding_id && (
                    <p className="mt-1">Bulgu: <Link href={`/bulgular/${i.finding_id}`} className="underline">{findingNumber.get(i.finding_id) ?? "aç"}</Link></p>
                  )}
                  {rowNeedsFinding && a.status === "yurutuluyor" && canRun && (
                    <p className="mt-1">
                      <Link href={findingFormUrl(a.id, i.id)} className="text-red-700 underline">Bu satır için bulgu aç</Link>
                    </p>
                  )}
                </li>
              );
            })}
          </ol>
        </section>
      )}

      {a.status === "yurutuluyor" && canRun && (
        <section className="mb-6 rounded border p-4 text-sm">
          <h2 className="mb-2 font-semibold">Denetimi raporla</h2>
          {(blockers.unanswered > 0 || blockers.unlinked > 0) && (
            <p className="mb-2 text-amber-800">
              {blockers.unanswered > 0 && `${blockers.unanswered} soru yanıtsız. `}
              {blockers.unlinked > 0 && `${blockers.unlinked} uygunsuzluk/gözlem bulguya bağlanmadı.`}
            </p>
          )}
          <ActionForm action={reportAudit}>
            <input type="hidden" name="audit_id" value={a.id} />
            <label className="flex flex-col gap-1">Rapor özeti (kapsam, örneklem, genel değerlendirme)
              <textarea name="summary" rows={3} className={`${INPUT} w-full`} required />
            </label>
            <button type="submit" className={BTN}>Raporla ve kapat</button>
          </ActionForm>
        </section>
      )}

      {(findings ?? []).length > 0 && (
        <section className="mb-6 text-sm">
          <h2 className="mb-2 text-lg font-semibold">Bu denetimin bulguları</h2>
          <ul className="list-disc pl-5">
            {(findings ?? []).map((f) => (
              <li key={f.id}><Link href={`/bulgular/${f.id}`} className="underline">{f.number}</Link> {f.title}</li>
            ))}
          </ul>
        </section>
      )}
    </>
  );
}

export default function AuditPage({ params }: { params: Promise<{ id: string }> }) {
  return (
    <main className="mx-auto w-full max-w-4xl p-6">
      <AppNav />
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <AuditContent params={params} />
      </Suspense>
    </main>
  );
}
