import { CHECK_ANSWERS, REPORT_CHECKS, type ReportData } from "@/lib/providers/audits";
import { Field, Grid, Text } from "@/app/saglayicilar/fields";

/** F-QM-013'ün denetçinin yazdığı alanları. Yanıtlar, bulgular ve kimlik bilgileri kayıttan gelir. */
export function ReportFields({ data, summary }: { data: ReportData; summary: string | null }) {
  return (
    <>
      <Text label="Görüşülen firma temsilcileri (ad, unvan)" name="representatives" defaultValue={data.representatives} required />
      <Grid>
        <Field label="Diğer denetçiler" name="auditors" defaultValue={data.auditors} />
        <Field label="Teknik uzman (varsa)" name="expert" defaultValue={data.expert} />
        <Field label="Esas alınan havuz / uluslararası denetim raporu" name="relied_report" defaultValue={data.relied_report} />
        <Field label="P-MM-001 teknik değerlendirme sonucu (yalnız MRO)" name="technical_result" defaultValue={data.technical_result} />
      </Grid>
      <Text label="İncelenen belgeler ve kayıtlar" name="documents" defaultValue={data.documents} />
      <fieldset className="space-y-3">
        <legend className="font-medium">Onay ve sözleşme kontrolü</legend>
        {REPORT_CHECKS.map(([key, label]) => (
          <fieldset key={key} className="rounded border p-3">
            <legend className="px-1">{label}</legend>
            {CHECK_ANSWERS.map(([v, t]) => (
              <label key={v} className="mr-5 inline-flex items-center gap-2 py-1"><input type="radio" name={`check_${key}`} value={v} defaultChecked={data.checks?.[key] === v} required />{t}</label>
            ))}
          </fieldset>
        ))}
        <p className="text-slate-600">Sözleşme henüz imzalanmamışsa sözleşme satırlarında &quot;Uyg. değil&quot; seçilir.</p>
      </fieldset>
      <Text label="Değerlendirme özeti" name="summary" defaultValue={summary ?? undefined} required />
    </>
  );
}
