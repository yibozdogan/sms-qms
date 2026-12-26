import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { PrintButton } from "@/app/denetim/[id]/rapor/print-button";
import { AUDIT_TYPE_LABEL, type AuditType } from "@/lib/audits/labels";
import { LEVEL_LABEL, SOURCE_LABEL, type EffectivenessResult, type Level, type Source } from "@/lib/findings/labels";
import { formatDate } from "@/lib/format";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Props = { params: Promise<{ id: string }> };
type Finding = {
  number: string; source: Source; level: Level; title: string; description: string; evidence: string | null; owner_name: string; raised_by: string | null;
  created_at: string; notified_at: string; due_date: string | null; original_due_date: string | null; area_code: string; area_name: string; audit_id: string | null;
  audit_number: string | null; regulation_code: string | null; requirement_ref: string | null; repeat_of_number: string | null; closed_at: string | null; closed_by: string | null;
  closure_note: string | null; effectiveness_due_on: string | null; effectiveness_result: EffectivenessResult | null; effectiveness_note: string | null; effectiveness_at: string | null;
  follow_up_number: string | null; provider_name: string | null; delivered_on: string | null; awaiting_delivery: boolean; related_number: string | null;
};
type Cap = {
  root_cause: string | null; correction: string | null; corrective_action: string | null; preventive_action: string | null; target_date: string | null; status: string;
  review_note: string | null; implementation_note: string | null; implemented_at: string | null;
};
type Extension = { requested_due_date: string; previous_due_date: string; reason: string; decision: string; created_at: string };

const TH = "border border-slate-500 bg-slate-100 p-1 text-left align-top font-medium";
const TD = "border border-slate-500 p-1 align-top whitespace-pre-line";
const day = (ts: string | null) => (ts ? new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(ts)) : "");

function Part({ title, rows, sign }: { title: string; rows: [string, string | null | undefined][]; sign?: string[] }) {
  return (
    <section className="mb-3">
      <h2 className="mb-1 break-after-avoid font-semibold">{title}</h2>
      <table className="w-full border-collapse">
        <tbody>
          {rows.map(([k, v]) => <tr key={k}><th scope="row" className={`${TH} w-1/3`}>{k}</th><td className={TD}>{v || "-"}</td></tr>)}
          {sign?.map((s) => <tr key={s} className="h-10"><th scope="row" className={TH}>{s}</th><td className={TD}>Ad soyad, tarih, imza:</td></tr>)}
        </tbody>
      </table>
    </section>
  );
}

// F-QM-008: bulgunun kaydından doldurulur. Sistemde tutulmayan alanlar "-" kalır, uydurulmaz.
async function FormContent({ params }: Props) {
  await io();
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const [{ data: f, error }, cap, extensions, people, basis] = await Promise.all([
    supabase.from("findings_status").select("*").eq("id", id).maybeSingle<Finding>(),
    supabase.from("corrective_actions").select("*").eq("finding_id", id).maybeSingle<Cap>(),
    supabase.from("finding_extensions").select("requested_due_date, previous_due_date, reason, decision, created_at").eq("finding_id", id).order("created_at").returns<Extension[]>(),
    supabase.from("profiles").select("id, full_name"),
    supabase.from("findings").select("basis").eq("id", id).maybeSingle<{ basis: string | null }>(),
  ]);
  const failed = error ?? cap.error ?? extensions.error ?? people.error ?? basis.error;
  if (failed) {
    console.error("F-QM-008 sorgusu başarısız:", failed.message);
    return <p className="text-red-700">Form yüklenemedi, sayfayı yenileyin.</p>;
  }
  if (!f) notFound();
  const { data: audit } = f.audit_id
    ? await supabase.from("audits").select("type, performed_on, started_at").eq("id", f.audit_id).maybeSingle<{ type: AuditType; performed_on: string | null; started_at: string | null }>()
    : { data: null };
  const name = (pid: string | null) => people.data?.find((p) => p.id === pid)?.full_name ?? "";
  const c = cap.data;
  const reviewed = c && ["onaylandi", "uygulandi"].includes(c.status) ? "Kabul edildi" : c?.status === "reddedildi" ? "İade edildi" : null;
  const director = "Emniyet ve Uyumluluk İzleme Direktörü";
  return (
    <article className="text-xs">
      <div className="mb-4 flex items-center justify-between text-sm print:hidden"><Link href={`/bulgular/${id}`} className="underline">← Bulguya dön</Link><PrintButton /></div>
      <h1 className="mb-3 text-lg font-semibold">F-QM-008 Uygunsuzluk (NCR) ve Düzeltici Faaliyet Formu</h1>
      <Part title="1. Genel bilgiler" rows={[
        ["NCR no", f.number], ["Açılış tarihi", day(f.created_at)], ["Bulgu sahibi", f.owner_name], ["Denetim sahası", `${f.area_code} ${f.area_name}`],
        ["Denetim raporu no", f.audit_number], ["Denetim / tespit tarihi", audit?.performed_on ? formatDate(audit.performed_on) : day(audit?.started_at ?? f.created_at)],
        ["Tebliğ tarihi", f.awaiting_delivery ? "Teslim teyidi bekleniyor" : f.delivered_on ? formatDate(f.delivered_on) : day(f.notified_at)], ["Kapatma tarihi", f.due_date ? formatDate(f.due_date) : null],
      ]} />
      <Part title="2. Bulgu kaynağı" rows={[
        ["Kaynak", f.provider_name !== null || f.source === "hizmet_saglayici" ? "Tedarikçi denetimi / tedarikçi kaynaklı" : SOURCE_LABEL[f.source]],
        ["Hizmet sağlayıcı", f.provider_name], ["Denetim türü", audit ? AUDIT_TYPE_LABEL[audit.type] : null], ["İlgili sağlayıcı bulgusu", f.related_number],
      ]} />
      <Part title="3. Uygunsuzluk" rows={[
        ["Tanım", `${f.title}\n${f.description}`], ["Dayandığı gereklilik", basis.data?.basis ?? (f.regulation_code ? `${f.regulation_code} ${f.requirement_ref}` : null)], ["Kanıt", f.evidence],
        ["Seviye", LEVEL_LABEL[f.level]], ["Tekrar eden bulgu mu?", f.repeat_of_number ? `Evet, önceki NCR: ${f.repeat_of_number}` : "Hayır"], ["NCR'ı açan", name(f.raised_by)],
      ]} sign={["Denetçi / NCR'ı açan", director, "Bulgu sahibi direktör"]} />
      <Part title="4. Düzeltme ve geçici önlem" rows={[["Yapılan düzeltme", c?.correction]]} />
      <Part title="5. Kök neden analizi" rows={[["Kök neden", c?.root_cause]]} />
      <Part title="6. Düzeltici faaliyet planı" rows={[["Düzeltici faaliyet", c?.corrective_action], ["Önleyici faaliyet", c?.preventive_action], ["Hedef tarih", c?.target_date ? formatDate(c.target_date) : null]]} sign={["Bulgu sahibi direktör"]} />
      <Part title="7. Plan değerlendirmesi" rows={[["Karar", reviewed], ["Açıklama", c?.review_note]]} sign={[director]} />
      <Part title="8. Ek süre" rows={(extensions.data ?? []).length === 0 ? [["Talep", "Yok"]] : extensions.data!.map((e) => [
        `Talep ${day(e.created_at)}`, `${formatDate(e.previous_due_date)} yerine ${formatDate(e.requested_due_date)}. ${e.reason}. Karar: ${e.decision === "onaylandi" ? "Verildi" : e.decision === "bekliyor" ? "Bekliyor" : "Verilmedi"}`])} />
      <Part title="9. Uygulama ve kapatma" rows={[
        ["Uygulanan faaliyetler ve kanıt", c?.implementation_note], ["Uygulama tarihi", day(c?.implemented_at ?? null)], ["Karar", f.closed_at ? "NCR kapatıldı" : "Açık"],
        ["Açıklama", f.closure_note], ["Kapanış tarihi", day(f.closed_at)], ["Kapatan", name(f.closed_by)],
      ]} sign={["Bulgu sahibi direktör", director]} />
      <Part title="10. Etkinlik değerlendirmesi" rows={[
        ["Planlanan tarih", f.effectiveness_due_on ? formatDate(f.effectiveness_due_on) : null], ["Sonuç", f.effectiveness_result === "etkin" ? "Etkili" : f.effectiveness_result ? "Etkili değil" : null],
        ["Değerlendirme notu", f.effectiveness_note], ["Değerlendirme tarihi", day(f.effectiveness_at)], ["Yeni NCR no", f.follow_up_number],
      ]} sign={["Denetçi", director]} />
    </article>
  );
}

export default function Fqm008Page(props: Props) {
  return (
    <main className="mx-auto w-full max-w-4xl p-6 print:p-0">
      <Suspense fallback={<p className="text-slate-600">Yükleniyor…</p>}><FormContent {...props} /></Suspense>
    </main>
  );
}
