import Link from "next/link";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DUE_CLASS, LEVEL_CLASS } from "@/app/bulgular/styles";
import { formatDate } from "@/lib/format";
import { EFFECTIVENESS_LABEL, LEVEL_LABEL, STATUS_LABEL, type DueStatus, type EffectivenessResult, type Level, type Status } from "@/lib/findings/labels";
import { remainingText } from "@/lib/providers/audits";
import { confirmDelivery } from "./audit-actions";
import { Field } from "./fields";
import { ProviderForm } from "./provider-form";

export type ProviderFinding = {
  id: string; number: string; title: string; level: Level; status: Status; due_status: DueStatus; due_date: string | null; created_at: string;
  awaiting_delivery: boolean; delivered_on: string | null; provider_id: string; provider_name: string | null; owner_name: string; audit_number: string | null;
  closed_at: string | null; closure_note: string | null; effectiveness_due_on: string | null; effectiveness_result: EffectivenessResult | null;
};
type Cap = { finding_id: string; root_cause: string | null; corrective_action: string | null; target_date: string | null; implementation_note: string | null };
type Doc = { id: string; finding_id: string; file_name: string };

export const PROVIDER_FINDING_COLUMNS =
  "id, number, title, level, status, due_status, due_date, created_at, awaiting_delivery, delivered_on, provider_id, provider_name, owner_name, audit_number, closed_at, closure_note, effectiveness_due_on, effectiveness_result";

const day = (ts: string) => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date(ts));

/** Sağlayıcı bulgularının kartları: Bulgular ekranı ve firma sayfası. Ayrıntılı işlem bulgu sayfasındadır. */
export async function FindingCards({ supabase, findings, isDirector, today, empty }: {
  supabase: SupabaseClient; findings: ProviderFinding[]; isDirector: boolean; today: string; empty: string;
}) {
  if (findings.length === 0) return <p className="text-sm text-slate-600">{empty}</p>;
  const ids = findings.map((f) => f.id);
  const [caps, docs] = await Promise.all([
    supabase.from("corrective_actions").select("finding_id, root_cause, corrective_action, target_date, implementation_note").in("finding_id", ids).returns<Cap[]>(),
    supabase.from("provider_documents").select("id, finding_id, file_name").in("finding_id", ids).neq("state", "hatali").returns<Doc[]>(),
  ]);
  if (caps.error || docs.error) {
    console.error("bulgu kartı sorgusu başarısız:", (caps.error ?? docs.error)?.message);
    return <p className="text-red-700">Bulgular yüklenemedi, sayfayı yenileyin.</p>;
  }
  return (
    <ul className="space-y-4 text-sm">
      {findings.map((f) => {
        const cap = caps.data?.find((c) => c.finding_id === f.id);
        const files = (docs.data ?? []).filter((d) => d.finding_id === f.id);
        const lines: [string, React.ReactNode][] = [
          ["Firma", <Link key="f" href={`/saglayicilar/firmalar/${f.provider_id}`} className="underline">{f.provider_name}</Link>],
          ["Denetim", f.audit_number ?? "Denetim dışı"],
          ["Sorumlu", f.owner_name],
          ["Teslim", formatDate(f.delivered_on)],
          ["Kapatma tarihi", formatDate(f.due_date)],
          ["Kök neden", cap?.root_cause ?? "-"],
          ["Düzeltici faaliyet", cap?.corrective_action ? `${cap.corrective_action}${cap.target_date ? ` (hedef ${formatDate(cap.target_date)})` : ""}` : "-"],
          ["Kanıt", <>{cap?.implementation_note ?? (files.length ? "" : "-")}{files.map((d) => <a key={d.id} href={`/saglayicilar/belge/${d.id}`} className="block break-all underline">{d.file_name}</a>)}</>],
          ["Kapanış", f.closed_at ? `${formatDate(day(f.closed_at))} ${f.closure_note ?? ""}` : "-"],
          ["Etkinlik", f.effectiveness_result ? EFFECTIVENESS_LABEL[f.effectiveness_result] : f.effectiveness_due_on ? `En geç ${formatDate(f.effectiveness_due_on)}` : "-"],
        ];
        return (
          <li key={f.id} className="rounded border p-4">
            <div className="mb-2 flex flex-wrap items-center gap-2">
              <Link href={`/bulgular/${f.id}`} className="font-semibold underline">{f.number}</Link>
              <span className={`rounded px-2 py-0.5 ${LEVEL_CLASS[f.level]}`}>{LEVEL_LABEL[f.level]}</span>
              <span className={`rounded px-2 py-0.5 ${f.status === "kapandi" ? "bg-slate-100 text-slate-700" : DUE_CLASS[f.due_status]}`}>{remainingText(f, today)}</span>
              {!f.awaiting_delivery && f.status !== "kapandi" && <span>{STATUS_LABEL[f.status]}</span>}
            </div>
            <p className="mb-3 font-medium">{f.title}</p>
            <dl className="grid gap-x-4 gap-y-1 sm:grid-cols-[9rem_1fr]">
              {lines.map(([k, v]) => <div key={k} className="contents"><dt className="text-slate-600">{k}</dt><dd className="whitespace-pre-line">{v}</dd></div>)}
            </dl>
            {f.awaiting_delivery && isDirector && (
              <div className="mt-3 border-t pt-3">
                <ProviderForm action={confirmDelivery} submitLabel="Firma teslim aldı">
                  <input type="hidden" name="finding_id" value={f.id} />
                  <Field label="Teslim tarihi (süre ertesi gün başlar)" name="on" type="date" defaultValue={today} min={day(f.created_at)} max={today} required />
                </ProviderForm>
              </div>
            )}
          </li>
        );
      })}
    </ul>
  );
}
