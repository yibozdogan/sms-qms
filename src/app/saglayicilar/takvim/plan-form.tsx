"use client";

import { useState } from "react";
import { latestReschedule } from "@/lib/audits/labels";
import { formatDate } from "@/lib/format";
import { AUDIT_METHODS, CANCEL_LABEL, PURPOSE_LABEL, UNSCHEDULED_LABEL, type AuditMethod, type AuditRow, type Purpose } from "@/lib/providers/audits";
import { METHOD_LABEL } from "@/lib/providers/labels";
import { cancelAudit, changeAudit, planAudit } from "../audit-actions";
import { Field, Grid, Panel, Select, Text } from "../fields";
import { ProviderForm } from "../provider-form";

type Auditor = readonly [string, string];

function MethodChoice({ value, onChange, writtenError }: { value: string; onChange: (m: AuditMethod) => void; writtenError: string | null }) {
  return (
    <fieldset className="space-y-1">
      <legend>Yöntem</legend>
      <div className="flex flex-wrap gap-x-5">
        {AUDIT_METHODS.map((m) => (
          <label key={m} className="flex items-center gap-2 py-1">
            <input type="radio" name="method" value={m} required checked={value === m} disabled={m === "yazili" && writtenError !== null} onChange={() => onChange(m)} />
            {METHOD_LABEL[m]}
          </label>
        ))}
      </div>
      {writtenError && <p className="text-slate-700">Yazılı seçilemez: {writtenError}</p>}
    </fieldset>
  );
}

/** writtenErrors: türe göre yazılı denetimin seçilememe nedeni; veritabanındaki kuralın kendisinden gelir. */
export function PlanForm({ serviceId, purposes, writtenErrors, auditors, due, today }: {
  serviceId: string; purposes: Purpose[]; writtenErrors: Partial<Record<Purpose, string | null>>; auditors: Auditor[]; due: string | null; today: string;
}) {
  const [purpose, setPurpose] = useState<Purpose>(purposes[0]);
  const [method, setMethod] = useState<string>("");
  const writtenError = writtenErrors[purpose] ?? null;
  const limit = purpose === "periyodik" && due && due >= today ? due : undefined;
  return (
    <ProviderForm action={planAudit} submitLabel="Denetimi planla" okText="Denetim planlandı.">
      <input type="hidden" name="service_id" value={serviceId} />
      <fieldset>
        <legend>Tür</legend>
        <div className="flex flex-wrap gap-x-5">
          {purposes.map((p) => (
            <label key={p} className="flex items-center gap-2 py-1">
              <input type="radio" name="purpose" value={p} checked={purpose === p}
                onChange={() => { setPurpose(p); if (method === "yazili" && writtenErrors[p]) setMethod(""); }} />{PURPOSE_LABEL[p]}
            </label>
          ))}
        </div>
      </fieldset>
      {purpose === "plansiz" && <Select label="Plansız denetimin nedeni" name="unscheduled_reason" options={Object.entries(UNSCHEDULED_LABEL)} empty="Seçin" required />}
      <MethodChoice value={method} onChange={setMethod} writtenError={writtenError} />
      <Grid>
        <Field label={limit ? `Tarih (en geç ${formatDate(limit)})` : "Tarih"} name="planned_date" type="date" min={today} max={limit} required />
        <Select label="Baş denetçi" name="lead_auditor_id" options={auditors} empty="Seçin" required />
      </Grid>
    </ProviderForm>
  );
}

/** Planlanmış denetimin değiştirilmesi ve iptali. */
export function ChangeForm({ audit, writtenError, auditors, today }: { audit: AuditRow; writtenError: string | null; auditors: Auditor[]; today: string }) {
  const [method, setMethod] = useState<string>(audit.method === "yazili" && writtenError ? "" : audit.method);
  const [day, setDay] = useState(audit.planned_date);
  const last = latestReschedule(audit.original_planned_date);
  return (
    <div className="space-y-3">
      <Panel title="Tarihi, yöntemi veya denetçiyi değiştir">
        <ProviderForm action={changeAudit} submitLabel="Değişikliği kaydet" okText="Değişiklik kaydedildi.">
          <input type="hidden" name="audit_id" value={audit.id} />
          <MethodChoice value={method} onChange={setMethod} writtenError={writtenError} />
          <Grid>
            <label className="flex flex-col gap-1"><span>{last >= today ? `Tarih (en geç ${formatDate(last)})` : "Tarih"}</span>
              <input type="date" name="planned_date" required value={day} max={last >= today ? last : undefined} onChange={(e) => setDay(e.target.value)} className="w-full rounded border px-2 py-2" />
            </label>
            <Select label="Baş denetçi" name="lead_auditor_id" options={auditors} defaultValue={audit.lead_auditor_id} required />
          </Grid>
          {last < today && <p className="text-slate-700">3 aylık yeniden planlama süresi {formatDate(last)} tarihinde geçti. Yeni tarih Sorumlu Müdür&apos;e bildirilir.</p>}
          {day !== audit.planned_date && <Text label="Tarih değişikliğinin gerekçesi" name="reason" required />}
        </ProviderForm>
      </Panel>
      <Panel title="Denetimi iptal et">
        <ProviderForm action={cancelAudit} submitLabel="İptal et">
          <input type="hidden" name="audit_id" value={audit.id} />
          <Select label="Neden" name="code" options={Object.entries(CANCEL_LABEL)} empty="Seçin" required />
          <Text label="Açıklama" name="note" required />
        </ProviderForm>
      </Panel>
    </div>
  );
}
