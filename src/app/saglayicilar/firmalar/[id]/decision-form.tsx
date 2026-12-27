"use client";

import { useState } from "react";
import { formatDate } from "@/lib/format";
import { supportsDecision, type AuditMethod } from "@/lib/providers/audits";
import { METHOD_LABEL, OPERATION_DECISION_LABEL, type DecisionOption, type Suggestion } from "@/lib/providers/labels";
import { decideOperation, decideStatus, rejectSuggestion } from "../../actions";
import { Field, FileField, Grid, INPUT, Select, Text } from "../../fields";
import { ProviderForm } from "../../provider-form";

type Base = { providerId: string; serviceId: string; lastEventId: string | null };

export type ReportedAudit = { id: string; number: string; method: AuditMethod; performed_on: string };

/** Kişinin ekranda gördüğü nedenler; arada yenisi çıktıysa veritabanı kararı geri çevirir. */
const Seen = ({ keys }: { keys: string[] }) => keys.map((k) => <input key={k} type="hidden" name="seen" value={k} />);

/** Direktör'ün statü kararı: yalnız seçilen kararın gerektirdiği alanlar görünür. audits: hizmetin onaylı raporları, yeni olan önce. Öneri varsa seçili gelir. seen: ekranda gösterilen bütün nedenler. overdue: süresi geçmiş Seviye 2 bulgu var, koşullu karar takip tarihi ister. */
export function DecisionForm({ options, audits, suggestion, seen, overdue, ...base }: Base & { options: DecisionOption[]; audits: ReportedAudit[]; suggestion?: Suggestion; seen: string[]; overdue: boolean }) {
  const [value, setValue] = useState<string>(suggestion?.target ?? "");
  const [impact, setImpact] = useState<string>("");
  const [auditId, setAuditId] = useState<string>(suggestion?.audit_id ?? "");
  const chosen = options.find((o) => o.value === value);
  const usable = audits.filter((a) => supportsDecision(a.method, value));
  const audit = usable.find((a) => a.id === auditId);
  return (
    <ProviderForm action={decideStatus} providerId={base.providerId} submitLabel="Kararı kaydet">
      <input type="hidden" name="service_id" value={base.serviceId} />
      <input type="hidden" name="last_event_id" value={base.lastEventId ?? ""} />
      <Seen keys={seen} />
      <div role="radiogroup" aria-label="Karar" className="flex flex-wrap gap-x-5 gap-y-2">
        {options.map((o) => (
          <label key={o.value} className="flex items-center gap-2 py-1">
            <input type="radio" name="status" value={o.value} checked={value === o.value} onChange={() => setValue(o.value)} required />{o.label}
          </label>
        ))}
      </div>
      {chosen && (
        <>
          {chosen.evaluation && usable.length > 0 && (
            <label className="flex flex-col gap-1"><span>Dayanak denetim</span>
              <select name="audit_id" value={audit?.id ?? ""} onChange={(e) => setAuditId(e.target.value)} className={INPUT}>
                <option value="">Sistem dışında yapılmış değerlendirme</option>
                {usable.map((a) => <option key={a.id} value={a.id}>{a.number}, {METHOD_LABEL[a.method]}, {formatDate(a.performed_on)}</option>)}
              </select>
            </label>
          )}
          {chosen.evaluation && !audit && (
            <Grid>
              <Select label="Değerlendirme yöntemi" name="method" options={Object.entries(METHOD_LABEL).filter(([k]) => value !== "onayli" || k === "yerinde" || k === "uzaktan")} empty="Seçin" required />
              <Field label="Değerlendirme tarihi" name="evaluated_on" type="date" required />
              <Field label="Rapor no (varsa)" name="report_no" />
              <FileField label="Değerlendirme belgesi" name="belge" required />
            </Grid>
          )}
          {(chosen.followUp || (overdue && value === "kosullu")) && <Field label="Takip tarihi (kapatma süresi değildir)" name="follow_up_on" type="date" required />}
          {chosen.impact && (
            <fieldset className="space-y-2 rounded border p-3">
              <legend className="px-1 font-medium">Operasyona etkisi var mı?</legend>
              <p className="text-slate-600">Planlı uçuş, bakım veya eğitim yapılamıyor ya da gecikiyorsa, gereken yerde başka onaylı sağlayıcı yoksa veya hizmetin geçici önlemle sürmesi gerekiyorsa etki vardır.</p>
              {[["evet", "Evet, Sorumlu Müdür'e gider"], ["hayir", "Hayır"]].map(([v, t]) => (
                <label key={v} className="mr-5 inline-flex items-center gap-2 py-1">
                  <input type="radio" name="impact" value={v} checked={impact === v} onChange={() => setImpact(v)} required />{t}
                </label>
              ))}
              {impact === "evet" && <Text label="Etkisi" name="impact_note" required />}
            </fieldset>
          )}
          <Text label="Gerekçe" name="note" required />
        </>
      )}
    </ProviderForm>
  );
}

export function RejectForm({ serviceId, suggestion }: { serviceId: string; suggestion: Suggestion }) {
  return (
    <ProviderForm action={rejectSuggestion} submitLabel="Statü değişmesin">
      <input type="hidden" name="service_id" value={serviceId} />
      <Seen keys={suggestion.reasons.map((r) => r.key)} />
      <p>Yeni bir neden çıkana kadar bu soru yeniden gelmez.</p>
      <Text label="Gerekçe" name="note" required />
    </ProviderForm>
  );
}

/** Sorumlu Müdür'ün operasyon kararı: Direktör'ün kararı zaten yürürlüktedir. */
export function OperationForm({ suspended, ...base }: Base & { suspended: boolean }) {
  const [value, setValue] = useState<string>("");
  const options = Object.entries(OPERATION_DECISION_LABEL).filter(([k]) => suspended || k === "karar_surer");
  return (
    <ProviderForm action={decideOperation} providerId={base.providerId} submitLabel="Kararı kaydet">
      <input type="hidden" name="service_id" value={base.serviceId} />
      <input type="hidden" name="last_event_id" value={base.lastEventId ?? ""} />
      <div role="radiogroup" aria-label="Operasyon kararı" className="flex flex-wrap gap-x-5 gap-y-2">
        {options.map(([k, t]) => (
          <label key={k} className="flex items-center gap-2 py-1">
            <input type="radio" name="decision" value={k} checked={value === k} onChange={() => setValue(k)} required />{t}
          </label>
        ))}
      </div>
      <Text label="Gerekçe" name="note" required />
      {value !== "" && value !== "karar_surer" && <FileField label="Risk değerlendirmesi" name="belge" required />}
    </ProviderForm>
  );
}
