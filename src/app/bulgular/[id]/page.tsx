import { Suspense, type ReactNode } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import {
  CAP_STATUS_LABEL, DUE_STATUS_LABEL, EFFECTIVENESS_LABEL, LEVEL_LABEL, SOURCE_LABEL, STATUS_LABEL, extensionBlocker,
  type DueStatus, type EffectivenessResult, type Level, type Source, type Status,
} from "@/lib/findings/labels";
import { ActionForm } from "../action-form";
import { decideExtension, markImplemented, recordEffectiveness, requestExtension, reviewCap, saveCap, verifyFinding } from "../actions";
import { DUE_CLASS, LEVEL_CLASS } from "../styles";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { addFindingDocument, confirmDelivery } from "@/app/saglayicilar/audit-actions";
import { Field, FileField, Panel } from "@/app/saglayicilar/fields";
import { ProviderForm } from "@/app/saglayicilar/provider-form";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const INPUT = "w-full rounded border px-2 py-1";
const BTN = "rounded bg-slate-900 px-3 py-1 text-white";
const BTN2 = "rounded border px-3 py-1";

type Finding = {
  id: string; number: string; source: Source; level: Level; status: Status; title: string; description: string; evidence: string | null;
  owner_id: string; owner_name: string; raised_by: string | null; notified_at: string; due_date: string | null; original_due_date: string | null;
  due_status: DueStatus; extended: boolean; area_code: string; area_name: string; requirement_id: string | null;
  regulation_code: string | null; requirement_ref: string | null; repeat_of_id: string | null; repeat_of_number: string | null;
  closed_at: string | null; closure_note: string | null; audit_id: string | null; audit_number: string | null;
  escalated_at: string | null; extension_limit: string | null;
  effectiveness_due_on: string | null; effectiveness_result: EffectivenessResult | null; effectiveness_note: string | null;
  effectiveness_at: string | null; follow_up_id: string | null; follow_up_number: string | null; created_at: string;
  provider_service_id: string | null; provider_id: string | null; provider_name: string | null; delivered_on: string | null; awaiting_delivery: boolean;
  related_finding_id: string | null; related_number: string | null;
};
type Cap = {
  root_cause: string | null; correction: string | null; corrective_action: string | null; preventive_action: string | null;
  target_date: string | null; status: string; submitted_at: string | null; reviewed_at: string | null; review_note: string | null;
  implementation_note: string | null; implemented_at: string | null;
};
type Extension = {
  id: string; requested_by: string; requested_due_date: string; previous_due_date: string; reason: string;
  decision: string; decided_by: string | null; decided_at: string | null; decision_note: string | null; created_at: string;
};

function dateTime(ts: string | null): string {
  if (!ts) return "-";
  return new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(ts));
}

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mb-6 rounded border p-4 text-sm">
      <h2 className="mb-3 font-semibold">{title}</h2>
      {children}
    </section>
  );
}

const CAP_LABELS = [
  ["root_cause", "Kök neden"],
  ["correction", "Düzeltme (anlık giderme)"],
  ["corrective_action", "Düzeltici faaliyet"],
  ["preventive_action", "Önleyici faaliyet"],
] as const;

async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
  await io();
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: f, error }, { data: cap }, { data: extensions }, { data: isCm }, { data: isAm }, { data: people }] = await Promise.all([
    supabase.from("findings_status").select("*").eq("id", id).maybeSingle<Finding>(),
    supabase.from("corrective_actions").select("*").eq("finding_id", id).maybeSingle<Cap>(),
    supabase.from("finding_extensions").select("*").eq("finding_id", id).order("created_at").returns<Extension[]>(),
    supabase.rpc("is_cm_editor"),
    supabase.rpc("has_role", { r: "accountable_manager" }),
    supabase.from("profiles").select("id, full_name"),
  ]);
  if (error) {
    console.error("bulgu sorgusu başarısız:", error.message);
    return <p className="text-red-700">Bulgu yüklenemedi.</p>;
  }
  if (!f) notFound();
  const [{ data: isDirector }, { data: related }, { data: docs }, { data: source }] = await Promise.all([
    supabase.rpc("has_role", { r: "compliance_manager" }),
    supabase.from("findings").select("id, number").eq("related_finding_id", id).order("number"),
    supabase.from("provider_documents").select("id, file_name").eq("finding_id", id).neq("state", "hatali").order("created_at"),
    supabase.from("findings").select("basis").eq("id", id).maybeSingle<{ basis: string | null }>(),
  ]);
  const today = istanbulToday();
  const openedOn = new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date(f.created_at));

  const name = (pid: string | null) => (people ?? []).find((p) => p.id === pid)?.full_name ?? "-";
  const isOwner = f.owner_id === user.id;
  const canWriteCap = (isOwner || !!isCm) && !f.awaiting_delivery && f.status === "acik" && (!cap || cap.status === "taslak" || cap.status === "reddedildi");
  const pending = (extensions ?? []).find((e) => e.decision === "bekliyor");
  const blocker = extensionBlocker({
    source: f.source, level: f.level, status: f.status, due_date: f.due_date, due_status: f.due_status,
    hasPending: !!pending, hasApproved: (extensions ?? []).some((e) => e.decision === "onaylandi"),
  });
  // Süresi geçmiş bulguda hedef tarih vadeden sonra olabilir; bulgu gecikmiş kalır.
  const capLimit = f.due_status === "overdue" ? null : f.due_date;
  let requirementBody: string | null = null;
  if (f.requirement_id) {
    const { data } = await supabase.from("requirements").select("body").eq("id", f.requirement_id).maybeSingle();
    requirementBody = data?.body ?? null;
  }

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <h1 className="text-2xl font-semibold">{f.number}</h1>
        <span className={`rounded px-2 py-0.5 text-sm ${LEVEL_CLASS[f.level]}`}>{LEVEL_LABEL[f.level]}</span>
        <span className="rounded bg-slate-100 px-2 py-0.5 text-sm">{STATUS_LABEL[f.status]}</span>
        <span className={`rounded px-2 py-0.5 text-sm ${DUE_CLASS[f.due_status]}`}>
          {f.awaiting_delivery ? "Teslim teyidi bekleniyor" : f.due_date ? `Vade ${formatDate(f.due_date)}` : DUE_STATUS_LABEL[f.due_status]}
          {f.extended && ` (ilk vade ${formatDate(f.original_due_date)})`}
        </span>
      </div>
      <h2 className="mb-4 text-lg">{f.title}</h2>
      {f.escalated_at && (
        <p className="mb-4 rounded bg-red-50 p-3 text-sm text-red-800">
          Süresinde kapanmadığı için {dateTime(f.escalated_at)} tarihinde Seviye 2&apos;den Seviye 1&apos;e yükseldi. Yeni süre verilmez.
        </p>
      )}

      <p className="mb-4 flex flex-wrap gap-4 text-sm">
        <Link href={`/bulgular/${f.id}/form`} className="underline">F-QM-008 olarak yazdır</Link>
        {f.provider_service_id && isDirector && <Link href={`/bulgular/yeni?ilgili=${f.id}`} className="underline">MMA&apos;nın kendi eksikliği için iç bulgu aç</Link>}
      </p>
      {f.provider_service_id && (
        <Section title="Hizmet sağlayıcı">
          <p><Link href={`/saglayicilar/firmalar/${f.provider_id}?hizmet=${f.provider_service_id}&sekme=bulgular`} className="underline">{f.provider_name}</Link></p>
          {f.delivered_on && <p>Firma {formatDate(f.delivered_on)} tarihinde teslim aldı; süre ertesi gün başladı.</p>}
          {f.awaiting_delivery && !isDirector && <p>Firmanın teslim aldığını Direktör teyit edince süre başlar.</p>}
          {f.awaiting_delivery && isDirector && (
            <ProviderForm action={confirmDelivery} submitLabel="Firma teslim aldı">
              <input type="hidden" name="finding_id" value={f.id} />
              <Field label="Teslim tarihi (süre ertesi gün başlar)" name="on" type="date" defaultValue={today} min={openedOn} max={today} required />
            </ProviderForm>
          )}
          {(docs ?? []).map((d) => <p key={d.id}><a href={`/saglayicilar/belge/${d.id}`} className="break-all underline">{d.file_name}</a></p>)}
          {f.status !== "kapandi" && (isOwner || isDirector) && (
            <div className="mt-3"><Panel title="Firmanın kök neden veya düzeltici faaliyet belgesini ekle">
              <ProviderForm action={addFindingDocument} providerId={f.provider_id!} submitLabel="Belgeyi ekle" okText="Belge eklendi.">
                <input type="hidden" name="finding_id" value={f.id} /><FileField label="Dosya" name="belge" required />
              </ProviderForm>
            </Panel></div>
          )}
        </Section>
      )}

      <Section title="Bulgu">
        <dl className="grid grid-cols-[12rem_1fr] gap-x-4 gap-y-2">
          <dt className="text-slate-500">Kaynak</dt>
          <dd>
            {SOURCE_LABEL[f.source]}
            {f.audit_id && <> · <Link href={`/denetim/${f.audit_id}`} className="underline">{f.audit_number}</Link></>}
          </dd>
          <dt className="text-slate-500">Saha</dt><dd>{f.area_code} — {f.area_name}</dd>
          <dt className="text-slate-500">Sorumlu</dt><dd>{f.owner_name}</dd>
          <dt className="text-slate-500">Açan / tebliğ</dt><dd>{name(f.raised_by)} · {dateTime(f.notified_at)}</dd>
          <dt className="text-slate-500">Dayandığı gereklilik</dt>
          <dd>
            {source?.basis ?? (f.regulation_code ? `${f.regulation_code} ${f.requirement_ref}` : "-")}
            {requirementBody && <p className="mt-1 whitespace-pre-line text-xs text-slate-600">{requirementBody}</p>}
          </dd>
          {f.repeat_of_id && (
            <>
              <dt className="text-slate-500">Önceki bulgu</dt>
              <dd><Link href={`/bulgular/${f.repeat_of_id}`} className="text-red-700 underline">{f.repeat_of_number}</Link></dd>
            </>
          )}
          {f.related_finding_id && (<><dt className="text-slate-500">Sağlayıcı bulgusu</dt><dd><Link href={`/bulgular/${f.related_finding_id}`} className="underline">{f.related_number}</Link></dd></>)}
          {(related ?? []).length > 0 && (<><dt className="text-slate-500">İlgili iç bulgu</dt><dd>{related!.map((r) => <Link key={r.id} href={`/bulgular/${r.id}`} className="mr-2 underline">{r.number}</Link>)}</dd></>)}
          <dt className="text-slate-500">Açıklama</dt><dd className="whitespace-pre-line">{f.description}</dd>
          {f.evidence && (<><dt className="text-slate-500">Kanıt</dt><dd className="whitespace-pre-line">{f.evidence}</dd></>)}
          {f.closed_at && (<><dt className="text-slate-500">Kapanış</dt><dd>{dateTime(f.closed_at)} · {f.closure_note}</dd></>)}
        </dl>
      </Section>

      <Section title={`Düzeltici faaliyet planı (CAP)${cap ? ` — ${CAP_STATUS_LABEL[cap.status] ?? cap.status}` : ""}`}>
        {cap?.status === "reddedildi" && cap.review_note && (
          <p className="mb-3 rounded bg-red-50 p-2 text-red-800">Ret gerekçesi: {cap.review_note}</p>
        )}
        {canWriteCap ? (
          <ActionForm action={saveCap} keepValues okText="Kaydedildi.">
            <input type="hidden" name="finding_id" value={f.id} />
            {CAP_LABELS.map(([k, label]) => (
              <label key={k} className="flex flex-col gap-1">{label}
                <textarea name={k} rows={2} className={INPUT} defaultValue={cap?.[k] ?? ""} />
              </label>
            ))}
            <label className="flex flex-col gap-1">Hedef tarih {capLimit && <span className="text-xs text-slate-500">(en geç {formatDate(capLimit)})</span>}
              <input type="date" name="target_date" className={`${INPUT} max-w-xs`} defaultValue={cap?.target_date ?? ""} max={capLimit ?? undefined} />
            </label>
            <div className="flex gap-2">
              <button type="submit" name="intent" value="save" className={BTN2}>Taslağı kaydet</button>
              <button type="submit" name="intent" value="submit" className={BTN}>Kaydet ve onaya sun</button>
            </div>
          </ActionForm>
        ) : cap ? (
          <dl className="grid grid-cols-[12rem_1fr] gap-x-4 gap-y-2">
            {CAP_LABELS.map(([k, label]) => (
              <div key={k} className="contents"><dt className="text-slate-500">{label}</dt><dd className="whitespace-pre-line">{cap[k] ?? "-"}</dd></div>
            ))}
            <dt className="text-slate-500">Hedef tarih</dt><dd>{formatDate(cap.target_date)}</dd>
            <dt className="text-slate-500">Sunuldu / değerlendirildi</dt><dd>{dateTime(cap.submitted_at)} / {dateTime(cap.reviewed_at)}</dd>
            {cap.implementation_note && (<><dt className="text-slate-500">Uygulama</dt><dd className="whitespace-pre-line">{dateTime(cap.implemented_at)} · {cap.implementation_note}</dd></>)}
          </dl>
        ) : (
          <p className="text-slate-500">CAP henüz yazılmadı. Sorumlu: {f.owner_name}.</p>
        )}

        {f.status === "cap_onay_bekliyor" && isCm && (
          <ActionForm action={reviewCap} className="mt-4 space-y-2 border-t pt-3">
            <input type="hidden" name="finding_id" value={f.id} />
            <label className="flex flex-col gap-1">Değerlendirme notu (ret için zorunlu)<textarea name="note" rows={2} className={INPUT} /></label>
            <div className="flex gap-2">
              <button type="submit" name="decision" value="approve" className={BTN}>CAP&apos;i onayla</button>
              <button type="submit" name="decision" value="reject" className={BTN2}>Reddet</button>
            </div>
          </ActionForm>
        )}
        {f.status === "cap_uygulaniyor" && (isOwner || isCm) && (
          <ActionForm action={markImplemented} className="mt-4 space-y-2 border-t pt-3">
            <input type="hidden" name="finding_id" value={f.id} />
            <label className="flex flex-col gap-1">Yapılanlar ve kanıt<textarea name="note" rows={3} className={INPUT} required /></label>
            <button type="submit" className={BTN}>Uygulandı olarak bildir</button>
          </ActionForm>
        )}
        {isCm && (f.status === "dogrulama_bekliyor" || (f.level === "gozlem" && f.status === "acik" && (!cap || cap.status === "taslak"))) && (
          <ActionForm action={verifyFinding} className="mt-4 space-y-2 border-t pt-3">
            <input type="hidden" name="finding_id" value={f.id} />
            <label className="flex flex-col gap-1">
              {f.status === "dogrulama_bekliyor" ? "Uygulama doğrulaması (görülen kanıt)" : "Gözlemi kapatma gerekçesi"}
              <textarea name="note" rows={3} className={INPUT} required />
            </label>
            <div className="flex gap-2">
              <button type="submit" name="decision" value="effective" className={BTN}>{f.status === "dogrulama_bekliyor" ? "Uygulandı, bulguyu kapat" : "Gözlemi kapat"}</button>
              {f.status === "dogrulama_bekliyor" && <button type="submit" name="decision" value="ineffective" className={BTN2}>Yetersiz, CAP yenilensin</button>}
            </div>
          </ActionForm>
        )}
      </Section>

      {f.effectiveness_due_on && (
        <Section title="Etkinlik değerlendirmesi">
          {f.effectiveness_result ? (
            <p className="whitespace-pre-line">
              <span className="font-medium">{EFFECTIVENESS_LABEL[f.effectiveness_result]}</span> · {dateTime(f.effectiveness_at)} · {f.effectiveness_note}
              {f.follow_up_id && <> · Yeni bulgu: <Link href={`/bulgular/${f.follow_up_id}`} className="underline">{f.follow_up_number}</Link></>}
            </p>
          ) : (
            <p>En geç {formatDate(f.effectiveness_due_on)} tarihinde değerlendirilir.</p>
          )}
          {!f.effectiveness_result && isCm && (
            <ActionForm action={recordEffectiveness} className="mt-4 space-y-2 border-t pt-3">
              <input type="hidden" name="finding_id" value={f.id} />
              <label className="flex flex-col gap-1">Değerlendirme (örneklem, kayıt, gözlem)<textarea name="note" rows={3} className={INPUT} required /></label>
              <label className="flex flex-col gap-1">Etkisizse açılacak bulgunun seviyesi
                <select name="level" className={`${INPUT} max-w-xs`} defaultValue="">
                  <option value="">Seçin</option>
                  <option value="seviye_1">{LEVEL_LABEL.seviye_1}</option>
                  <option value="seviye_2">{LEVEL_LABEL.seviye_2}</option>
                </select>
              </label>
              <div className="flex gap-2">
                <button type="submit" name="decision" value="effective" className={BTN}>Etkin</button>
                <button type="submit" name="decision" value="ineffective" className={BTN2}>Etkisiz, yeni bulgu aç</button>
              </div>
            </ActionForm>
          )}
        </Section>
      )}

      <Section title="Ek süre">
        {(extensions ?? []).length > 0 ? (
          <ul className="mb-3 space-y-2">
            {(extensions ?? []).map((e) => (
              <li key={e.id} className="border-t pt-2 first:border-t-0 first:pt-0">
                {formatDate(e.previous_due_date)} → {formatDate(e.requested_due_date)} · {name(e.requested_by)} · {e.reason}
                <span className="ml-2 rounded bg-slate-100 px-1 text-xs">
                  {e.decision === "bekliyor" ? "Karar bekliyor" : e.decision === "onaylandi" ? "Onaylandı" : "Reddedildi"}
                </span>
                {e.decided_at && <span className="text-xs text-slate-500"> · {e.decided_by ? name(e.decided_by) : "Sistem"}, {dateTime(e.decided_at)}{e.decision_note ? `: ${e.decision_note}` : ""}</span>}
              </li>
            ))}
          </ul>
        ) : (
          <p className="mb-3 text-slate-500">Ek süre talebi yok.</p>
        )}
        {pending && (isCm || isAm) && pending.requested_by !== user.id && (
          <ActionForm action={decideExtension} className="space-y-2 border-t pt-3">
            <input type="hidden" name="finding_id" value={f.id} />
            <input type="hidden" name="extension_id" value={pending.id} />
            <label className="flex flex-col gap-1">Karar notu (ret için zorunlu)<textarea name="note" rows={2} className={INPUT} /></label>
            <div className="flex gap-2">
              <button type="submit" name="decision" value="approve" className={BTN}>Ek süreyi onayla</button>
              <button type="submit" name="decision" value="reject" className={BTN2}>Reddet</button>
            </div>
          </ActionForm>
        )}
        {!blocker && (isOwner || isCm) && (
          <ActionForm action={requestExtension} className="flex flex-wrap items-end gap-3 border-t pt-3">
            <input type="hidden" name="finding_id" value={f.id} />
            <label className="flex flex-col gap-1">İstenen vade
              <input type="date" name="requested_due_date" className="rounded border px-2 py-1" max={f.extension_limit ?? undefined} required />
            </label>
            <label className="flex min-w-64 flex-1 flex-col gap-1">Gerekçe<input name="reason" className={INPUT} required /></label>
            <button type="submit" className={BTN2}>Ek süre iste</button>
          </ActionForm>
        )}
        <p className="mt-2 text-xs text-slate-500">
          {blocker ?? (f.extension_limit
            ? `Ek süre bir kez ve en geç ${formatDate(f.extension_limit)} tarihine kadar verilir; onay için CAP'in kabul edilmiş olması gerekir (P-QM-007 5.10).`
            : "Süreyi denetleyen kuruluş belirler; verilen süreyi gerekçesiyle kaydedin (P-QM-007 5.9(4)).")}
        </p>
      </Section>
    </>
  );
}

export default function FindingPage({ params }: { params: Promise<{ id: string }> }) {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <p className="mb-4 text-sm"><Link href="/bulgular" className="hover:underline">← Bulgular</Link></p>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <FindingContent params={params} />
      </Suspense>
    </main>
  );
}
