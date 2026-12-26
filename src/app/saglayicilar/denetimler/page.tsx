import { AUDIT_STATUSES, AUDIT_STATUS_LABEL } from "@/lib/audits/labels";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { AUDIT_ROW_COLUMNS, type AuditRow } from "@/lib/providers/audits";
import { SERVICE_TYPE_LABEL, SERVICE_TYPES, type ServiceType } from "@/lib/providers/labels";
import { AuditTable } from "../audit-table";
import { INPUT } from "../fields";
import { requireFull } from "../session";
import { ProviderShell } from "../shell";

type Params = Promise<Record<string, string | string[] | undefined>>;

async function AuditsContent({ searchParams }: { searchParams: Params }) {
  const { supabase } = await requireFull();
  const q = await searchParams;
  const service = SERVICE_TYPES.find((t) => t === q.hizmet);
  const status = AUDIT_STATUSES.find((s) => s === q.durum);
  const search = typeof q.ara === "string" ? q.ara.trim().slice(0, 100) : "";
  let query = supabase.from("audits_status").select(AUDIT_ROW_COLUMNS).not("provider_service_id", "is", null).order("planned_date", { ascending: false });
  if (status) query = query.eq("status", status);
  const [{ data, error }, { data: services, error: serviceError }] = await Promise.all([
    query.returns<AuditRow[]>(),
    supabase.from("provider_services").select("id, service_type").returns<{ id: string; service_type: ServiceType }[]>(),
  ]);
  if (error || serviceError) {
    console.error("denetim sorgusu başarısız:", (error ?? serviceError)?.message);
    return <p className="text-red-700">Denetimler yüklenemedi, sayfayı yenileyin.</p>;
  }
  const typeOf = new Map((services ?? []).map((s) => [s.id, s.service_type]));
  const needle = search.toLocaleLowerCase("tr");
  const rows = (data ?? []).filter((a) => (!service || typeOf.get(a.provider_service_id) === service)
    && (!needle || `${a.number} ${a.title} ${a.lead_auditor_name}`.toLocaleLowerCase("tr").includes(needle)));
  return (
    <>
      <form className="mb-4 flex flex-wrap items-end gap-3 text-sm">
        <label className="flex flex-col gap-1">Ara<input name="ara" defaultValue={search} placeholder="Firma, rapor no, denetçi" className={INPUT} /></label>
        <label className="flex flex-col gap-1">Hizmet
          <select name="hizmet" defaultValue={service ?? ""} className={INPUT}><option value="">Tümü</option>{SERVICE_TYPES.map((t) => <option key={t} value={t}>{SERVICE_TYPE_LABEL[t]}</option>)}</select>
        </label>
        <label className="flex flex-col gap-1">Durum
          <select name="durum" defaultValue={status ?? ""} className={INPUT}><option value="">Tümü</option>{AUDIT_STATUSES.map((s) => <option key={s} value={s}>{AUDIT_STATUS_LABEL[s]}</option>)}</select>
        </label>
        <button type="submit" className="rounded border px-3 py-2">Süz</button>
      </form>
      <AuditTable rows={rows} today={istanbulToday()} empty="Bu süzgeçle denetim yok." />
    </>
  );
}

export default function ProviderAuditsPage({ searchParams }: { searchParams: Params }) {
  return <ProviderShell title="Denetimler"><AuditsContent searchParams={searchParams} /></ProviderShell>;
}
