import Link from "next/link";
import { formatDate } from "@/lib/format";
import { DOCUMENT_STATE_LABEL, DOCUMENT_TYPE_LABEL, SERVICE_TYPE_LABEL, SERVICE_TYPES, type ServiceType } from "@/lib/providers/labels";
import { requireFull } from "../session";
import { ProviderShell } from "../shell";
import { INPUT } from "../fields";
import { ResponsiveTable, type Column } from "../table";

type Doc = {
  id: string; provider_id: string; type: string; revision: string | null; document_date: string | null; valid_until: string | null; file_name: string;
  state: string; void_reason: string | null; provider: { name: string } | null; service: { service_type: ServiceType; station: string | null } | null;
};
type AuditReport = { id: string; number: string; title: string; performed_on: string };
type Params = Promise<Record<string, string | string[] | undefined>>;

async function DocumentsContent({ searchParams }: { searchParams: Params }) {
  const { supabase } = await requireFull();
  const q = await searchParams;
  const service = SERVICE_TYPES.find((t) => t === q.hizmet);
  const type = typeof q.tur === "string" && q.tur in DOCUMENT_TYPE_LABEL ? q.tur : undefined;
  const old = q.eski === "1";

  let query = supabase.from("provider_documents")
    .select(`id, provider_id, type, revision, document_date, valid_until, file_name, state, void_reason, provider:service_providers!provider_documents_provider_id_fkey(name), service:provider_services!provider_documents_service_id_fkey${service ? "!inner" : ""}(service_type, station)`)
    .order("created_at", { ascending: false });
  if (service) query = query.eq("service.service_type", service);
  if (type) query = query.eq("type", type);
  if (!old) query = query.eq("state", "guncel");
  // Onaylı denetim raporları dosya değil kayıttır; belge listesinin üstünde yer alır.
  let reportQuery = supabase.from("audits").select(`id, number, title, performed_on, service:provider_services!audits_provider_service_id_fkey!inner(service_type)`)
    .eq("status", "raporlandi").order("performed_on", { ascending: false });
  if (service) reportQuery = reportQuery.eq("service.service_type", service);
  const [{ data, error }, reports] = await Promise.all([query.returns<Doc[]>(), reportQuery.returns<AuditReport[]>()]);
  if (error || reports.error) {
    console.error("belge sorgusu başarısız:", (error ?? reports.error)?.message);
    return <p className="text-red-700">Belgeler yüklenemedi, sayfayı yenileyin.</p>;
  }
  const columns: Column<Doc>[] = [
    { head: "Belge", cell: (d) => <a href={`/saglayicilar/belge/${d.id}`} className="break-all underline">{d.file_name}</a> },
    { head: "Tür", cell: (d) => DOCUMENT_TYPE_LABEL[d.type] ?? d.type },
    { head: "Firma", cell: (d) => <Link href={`/saglayicilar/firmalar/${d.provider_id}`} className="underline">{d.provider?.name ?? "-"}</Link> },
    { head: "Hizmet", cell: (d) => (d.service ? `${SERVICE_TYPE_LABEL[d.service.service_type]}${d.service.station ? `, ${d.service.station}` : ""}` : "-") },
    { head: "Belge tarihi", cell: (d) => formatDate(d.document_date) },
    { head: "Geçerlilik", cell: (d) => formatDate(d.valid_until) },
    { head: "Durum", cell: (d) => <>{DOCUMENT_STATE_LABEL[d.state]}{d.void_reason && <span className="block text-xs text-slate-600">{d.void_reason}</span>}</> },
  ];
  return (
    <>
      <form className="mb-4 flex flex-wrap items-end gap-3 text-sm">
        <label className="flex flex-col gap-1">Hizmet
          <select name="hizmet" defaultValue={service ?? ""} className={INPUT}>
            <option value="">Tümü</option>
            {SERVICE_TYPES.map((t) => <option key={t} value={t}>{SERVICE_TYPE_LABEL[t]}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Tür
          <select name="tur" defaultValue={type ?? ""} className={INPUT}>
            <option value="">Tümü</option>
            {Object.entries(DOCUMENT_TYPE_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
        </label>
        <label className="flex items-center gap-2 py-2"><input type="checkbox" name="eski" value="1" defaultChecked={old} />Eski sürümleri göster</label>
        <button type="submit" className="rounded border px-3 py-2">Süz</button>
      </form>
      {!type && (
        <section className="mb-6 text-sm">
          <h2 className="mb-2 text-lg font-semibold">Onaylı denetim raporları</h2>
          {(reports.data ?? []).length === 0 ? <p className="text-slate-600">Rapor yok.</p> : (
            <ul className="space-y-1">{reports.data!.map((r) => <li key={r.id}><Link href={`/denetim/${r.id}/rapor`} className="underline">{r.number}</Link> {r.title}, {formatDate(r.performed_on)}</li>)}</ul>
          )}
        </section>
      )}
      <ResponsiveTable rows={data ?? []} columns={columns} empty="Bu süzgeçle belge yok." />
    </>
  );
}

export default function DocumentsPage({ searchParams }: { searchParams: Params }) {
  return <ProviderShell title="Belgeler"><DocumentsContent searchParams={searchParams} /></ProviderShell>;
}
