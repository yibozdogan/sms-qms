import Link from "next/link";
import { formatDate } from "@/lib/format";
import { SERVICE_TYPE_LABEL, type Approval, type RegisterRow, type ServiceType } from "@/lib/providers/labels";
import { providerSession } from "../session";
import { ProviderShell } from "../shell";
import { ResponsiveTable, type Column } from "../table";

type StaffRow = {
  service_id: string; name: string; country: string; station: string | null; service_type: ServiceType; scope: string;
  approvals: Pick<Approval, "name" | "authority" | "valid_until">[]; temporary_measure: boolean;
};

function Approvals({ list }: { list: Pick<Approval, "name" | "authority" | "valid_until">[] }) {
  if (list.length === 0) return <>MMA onayı altında</>;
  return <ul>{list.map((a) => <li key={`${a.authority}-${a.name}`}>{a.authority}, {a.name}: {a.valid_until ? formatDate(a.valid_until) : "süresiz"}</li>)}</ul>;
}

const place = (r: { country: string; station: string | null }) => (r.station ? `${r.country}, ${r.station}` : r.country);

async function ApprovedContent() {
  const { supabase, full } = await providerSession();
  if (!full) {
    const { data, error } = await supabase.rpc("approved_provider_list").returns<StaffRow[]>();
    if (error || !Array.isArray(data)) return <p className="text-red-700">Liste yüklenemedi, sayfayı yenileyin.</p>;
    const columns: Column<StaffRow & { id: string }>[] = [
      { head: "Firma", cell: (r) => <>{r.name}{r.temporary_measure && <span className="block text-xs text-amber-800">Geçici önlemle</span>}</> },
      { head: "Hizmet", cell: (r) => <>{SERVICE_TYPE_LABEL[r.service_type]}<span className="block text-xs text-slate-600">{r.scope}</span></> },
      { head: "Ülke / istasyon", cell: place },
      { head: "Otorite ve geçerlilik", cell: (r) => <Approvals list={r.approvals} /> },
    ];
    return <ResponsiveTable rows={data.map((r) => ({ ...r, id: r.service_id }))} columns={columns} empty="Onaylı listede firma yok." />;
  }

  const { data, error } = await supabase.from("provider_register").select("*").eq("listed", true).order("name").returns<RegisterRow[]>();
  if (error) {
    console.error("provider_register sorgusu başarısız:", error.message);
    return <p className="text-red-700">Liste yüklenemedi, sayfayı yenileyin.</p>;
  }
  const columns: Column<RegisterRow>[] = [
    { head: "Firma", cell: (r) => <><Link href={`/saglayicilar/firmalar/${r.provider_id}?hizmet=${r.id}`} className="underline">{r.name}</Link>{r.temporary_measure && <span className="block text-xs text-amber-800">Geçici önlemle</span>}</> },
    { head: "Hizmet", cell: (r) => <>{SERVICE_TYPE_LABEL[r.service_type]}<span className="block text-xs text-slate-600">{r.scope}</span></> },
    { head: "Ülke / istasyon", cell: place },
    { head: "Otorite ve geçerlilik", cell: (r) => <Approvals list={r.approvals} /> },
    { head: "Sözleşme bitişi", cell: (r) => formatDate(r.contract_ends_on) },
    { head: "Son denetim", cell: (r) => (r.last_evaluation_method === "rapor" ? "Rapor esas alınır" : formatDate(r.last_evaluated_on)) },
    { head: "Sonraki denetim", cell: (r) => formatDate(r.next_evaluation_on) },
  ];
  return (
    <>
      <p className="mb-4 flex flex-wrap gap-3 text-sm">
        <Link href="/saglayicilar/f-qm-010" className="rounded border px-3 py-2">F-QM-010 yazdır</Link>
        <a href="/saglayicilar/f-qm-010/csv" className="rounded border px-3 py-2">F-QM-010 CSV indir</a>
      </p>
      <ResponsiveTable rows={data ?? []} columns={columns} empty="Onaylı listede firma yok. Yeni firma Firmalar ekranından eklenir." />
    </>
  );
}

export default function ApprovedProvidersPage() {
  return <ProviderShell title="Onaylı hizmet sağlayıcılar"><ApprovedContent /></ProviderShell>;
}
