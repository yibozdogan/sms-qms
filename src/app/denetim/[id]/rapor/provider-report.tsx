import { Fragment } from "react";
import Link from "next/link";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { ProviderResult } from "@/lib/audits/labels";
import { LEVEL_LABEL, type Level } from "@/lib/findings/labels";
import { formatDate } from "@/lib/format";
import { CHECK_ANSWERS, PURPOSE_LABEL, REPORT_CHECKS, UNSCHEDULED_LABEL, answerSummary, auditOutcome, bySection, type AuditMethod, type Purpose, type ReportData } from "@/lib/providers/audits";
import { APPROVAL_STATE_LABEL, METHOD_LABEL, SERVICE_TYPE_LABEL, TIER_LABEL, statusLabel, type ProviderStatus, type ServiceType } from "@/lib/providers/labels";
import { PrintButton } from "./print-button";

type Report = {
  number: string; purpose: Purpose; method: AuditMethod; unscheduled_reason: string | null; performed_on: string | null; planned_date: string; program: string | null;
  lead_auditor: string; summary: string | null; data: ReportData; checklist: string | null; decisions: Decision[];
  provider: { name: string; country: string; city: string; station: string | null; service_type: ServiceType; scope: string; approval_state: keyof typeof APPROVAL_STATE_LABEL; tier: number; manager: string };
  approvals: { name: string; authority: string; number: string; valid_until: string | null }[];
  items: { no: number; section?: string | null; question: string; result: ProviderResult | null; note: string | null; ref: string | null; files: number }[];
  findings: { number: string; title: string; description: string; level: Level; due_date: string | null; item: number | null }[];
  revision?: number; revision_reason?: string | null; approved_at?: string; approved_by?: string;
};
type Decision = { new_status: ProviderStatus | null; note: string; created_at: string };

const RESULT: Record<ProviderResult, string> = { uygun: "U", uygunsuz: "UD", uygulanmaz: "UY", sorulmadi: "S" };
const TH = "border border-slate-500 bg-slate-100 p-1 text-left align-top";
const TD = "border border-slate-500 p-1 align-top";
const day = (ts: string) => new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(ts));

function Rows({ rows }: { rows: [string, React.ReactNode][] }) {
  return <table className="mb-4 w-full border-collapse"><tbody>{rows.map(([k, v]) => <tr key={k}><th scope="row" className={`${TH} w-1/3 font-medium`}>{k}</th><td className={`${TD} whitespace-pre-line`}>{v || "-"}</td></tr>)}</tbody></table>;
}
const Title = ({ children }: { children: React.ReactNode }) => <h2 className="mb-1 mt-4 break-after-avoid font-semibold">{children}</h2>;

/** F-QM-013. Onaylı raporda saklanan sürüm, öncesinde taslak gösterilir. Metin üretmez; yalnız kayıttakini yazar. */
export async function ProviderReport({ supabase, auditId, revision }: { supabase: SupabaseClient; auditId: string; revision: number | null }) {
  const { data, error } = await supabase.rpc("provider_report", { p_audit: auditId, p_revision: revision });
  const r = data as Report | null;
  if (error || !r) {
    if (error) console.error("denetim raporu okunamadı:", error.message);
    return <p className="text-red-700">Rapor yüklenemedi, sayfayı yenileyin.</p>;
  }
  const draft = r.revision === undefined;
  const s = answerSummary(r.items);
  const skipped = r.items.filter((i) => i.result === "sorulmadi");
  const count = (l: Level) => r.findings.filter((f) => f.level === l).length;
  const answer = (k: (typeof REPORT_CHECKS)[number][0]) => CHECK_ANSWERS.find(([v]) => v === r.data.checks?.[k])?.[1] ?? "-";
  return (
    <article className="text-xs">
      <div className="mb-4 flex items-center justify-between text-sm print:hidden"><Link href={`/denetim/${auditId}`} className="underline">← Denetime dön</Link><PrintButton /></div>
      <h1 className="text-lg font-semibold">F-QM-013 Hizmet Sağlayıcı Denetim ve Değerlendirme Raporu</h1>
      {draft ? <p className="my-2 font-medium text-amber-900">Taslak: rapor henüz onaylanmadı.</p>
        : <p className="my-2">Revizyon {r.revision}{r.revision_reason && ` (${r.revision_reason})`}, sistemde onaylayan: {r.approved_by}, {day(r.approved_at!)}{r.approved_by === r.lead_auditor && ". Baş denetçi ile onaylayan aynı kişidir"}</p>}
      <Title>1. Genel bilgiler</Title>
      <Rows rows={[
        ["Rapor no", r.number], ["Rapor tarihi", r.approved_at ? day(r.approved_at) : ""], ["Hizmet sağlayıcı", `${r.provider.name}, ${r.provider.country} / ${r.provider.city}`],
        ["Denetim tarihi", formatDate(r.performed_on)], ["Yer / istasyon (ICAO)", r.provider.station ?? r.provider.city], ["Sözleşmeyi yürüten direktör", r.provider.manager],
        ["Program", r.program], ["Hizmet türü ve kapsamı", `${SERVICE_TYPE_LABEL[r.provider.service_type]}: ${r.provider.scope}`],
        ["Onay durumu", APPROVAL_STATE_LABEL[r.provider.approval_state]], ["Kademe", TIER_LABEL[r.provider.tier]],
      ]} />
      <Title>2. Değerlendirme türü ve yöntemi</Title>
      <Rows rows={[["Tür", PURPOSE_LABEL[r.purpose]], ["Yöntem", METHOD_LABEL[r.method]], ...(r.unscheduled_reason ? [["Plansız denetimin nedeni", UNSCHEDULED_LABEL[r.unscheduled_reason]] as [string, string]] : []),
        ...(r.method === "yazili" && r.purpose === "periyodik" ? [["Yazılı denetim koşulları", "Dört koşul plan yapılırken ve denetim başlarken sistemce denetlendi (P-QM-013 5.6(3))"] as [string, string]] : [])]} />
      <Title>3. Denetim ekibi ve görüşülenler</Title>
      <Rows rows={[["Baş denetçi", r.lead_auditor], ["Denetçi", r.data.auditors], ["Teknik uzman", r.data.expert], ["Hizmet sağlayıcı temsilcileri", r.data.representatives]]} />
      <Title>4. Kapsam ve dayanaklar</Title>
      <Rows rows={[["Kontrol listesi", r.checklist], ["İncelenen belgeler ve kayıtlar", r.data.documents], ["Esas alınan denetim raporu", r.data.relied_report], ["P-MM-001 teknik değerlendirme sonucu", r.data.technical_result]]} />
      <Title>5. Onay ve sözleşme kontrolü</Title>
      <Rows rows={[["Onay / ruhsat", r.approvals.map((x) => `${x.name}, ${x.authority}, ${x.number}, ${x.valid_until ? `geçerlilik ${formatDate(x.valid_until)}` : "süresiz"}`).join("\n")], ...REPORT_CHECKS.map(([k, label]) => [label, answer(k)] as [string, string])]} />
      <Title>6. Değerlendirme özeti</Title>
      <p className="whitespace-pre-line border border-slate-500 p-2">{r.summary ?? "-"}</p>
      <p className="mt-2">{s.total} madde: {s.uygun} uygun, {s.uygunsuz} uygun değil, {s.uygulanmaz} uygulanamaz, {s.sorulmadi} sorulmadı. Kanıtı yazılmamış uygun madde sayısı: {s.kanitsiz}.</p>
      {skipped.length > 0 && <><p className="mt-2 font-medium">Sorulmayan maddeler (uygun sayılmaz)</p><ul>{skipped.map((i) => <li key={i.no}>{i.no}. {i.question}: {i.note}</li>)}</ul></>}
      <Title>7. Bulgular: {auditOutcome(r.findings.map((f) => f.level))}</Title>
      {r.findings.length > 0 && (
        <table className="mb-2 w-full border-collapse"><thead><tr>{["Madde", "Bulgu", "Dayanak", "Seviye", "NCR no", "Kapatma tarihi"].map((h) => <th key={h} scope="col" className={TH}>{h}</th>)}</tr></thead>
          <tbody>{r.findings.map((f) => <tr key={f.number} className="break-inside-avoid"><td className={TD}>{f.item ?? "-"}</td><td className={TD}>{f.title}<br />{f.description}</td><td className={TD}>{r.items.find((i) => i.no === f.item)?.ref ?? "-"}</td><td className={TD}>{LEVEL_LABEL[f.level]}</td><td className={TD}>{f.number}</td><td className={TD}>{f.level === "gozlem" ? "-" : f.due_date ? formatDate(f.due_date) : "Teslim teyidiyle başlar"}</td></tr>)}</tbody></table>
      )}
      <p>Seviye 1: {count("seviye_1")}, Seviye 2: {count("seviye_2")}, Gözlem: {count("gozlem")}</p>
      <Title>8. Sonuç ve statü kararı</Title>
      <Rows rows={r.decisions.length > 0 ? r.decisions.map((d) => [`${day(d.created_at)}: ${statusLabel(d.new_status)}`, d.note] as [string, string]) : [["Statü", "Bu rapora dayanan karar henüz kaydedilmedi"]]} />
      <Title>9. Dağıtım</Title>
      <Rows rows={[["Hizmet sağlayıcıya gönderim tarihi", "\u00a0"], ["İlgili direktöre iletim tarihi", "\u00a0"]]} />
      <Title>10. İmzalar</Title>
      <table className="mb-6 w-full border-collapse"><thead><tr>{["", "Ad soyad / unvan", "İmza", "Tarih"].map((h) => <th key={h} scope="col" className={TH}>{h}</th>)}</tr></thead>
        <tbody>{[["Baş denetçi", r.lead_auditor], ["Emniyet ve Uyumluluk İzleme Direktörü", r.approved_by ?? ""], ["Sorumlu Müdür (gerekirse)", ""]].map(([k, v]) => <tr key={k} className="h-10"><th scope="row" className={TH}>{k}</th><td className={TD}>{v}</td><td className={TD} /><td className={TD} /></tr>)}</tbody></table>
      <Title>Ek: Kontrol listesi</Title>
      <table className="w-full border-collapse"><thead><tr>{["No", "Madde", "Dayanak", "Sonuç", "Kanıt / gerekçe"].map((h) => <th key={h} scope="col" className={TH}>{h}</th>)}</tr></thead>
        <tbody>{bySection(r.items).map((g) => <Fragment key={g.items[0].no}>{g.title && <tr className="break-after-avoid"><th colSpan={5} scope="colgroup" className={TH}>{g.title}</th></tr>}{g.items.map((i) => <tr key={i.no} className="break-inside-avoid"><td className={TD}>{i.no}</td><td className={TD}>{i.question}</td><td className={TD}>{i.ref ?? "-"}</td><td className={TD}>{i.result ? RESULT[i.result] : "-"}</td><td className={TD}>{i.note}{i.files > 0 && ` (${i.files} dosya)`}</td></tr>)}</Fragment>)}</tbody></table>
      <p className="mt-1">U: Uygun, UD: Uygun değil, UY: Uygulanamaz, S: Sorulmadı.</p>
    </article>
  );
}
