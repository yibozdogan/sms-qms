import Link from "next/link";
import { SERVICE_TYPE_LABEL, listState, type RegisterRow } from "@/lib/providers/labels";
import { requireFull } from "../session";
import { ProviderShell } from "../shell";
import { ResponsiveTable, type Column } from "../table";

const STATE_CLASS = { "Onaylı listede": "bg-green-100 text-green-900", Aday: "bg-slate-200 text-slate-900", "Hizmet alınmaz": "bg-red-100 text-red-900" } as const;

async function CompaniesContent() {
  const { supabase } = await requireFull();
  const { data, error } = await supabase.from("provider_register").select("*").order("name").returns<RegisterRow[]>();
  if (error) {
    console.error("provider_register sorgusu başarısız:", error.message);
    return <p className="text-red-700">Firmalar yüklenemedi, sayfayı yenileyin.</p>;
  }
  const columns: Column<RegisterRow>[] = [
    { head: "Firma", cell: (r) => <Link href={`/saglayicilar/firmalar/${r.provider_id}?hizmet=${r.id}`} className="underline">{r.name}</Link> },
    { head: "Hizmet", cell: (r) => <>{SERVICE_TYPE_LABEL[r.service_type]}{r.station ? `, ${r.station}` : ""}<span className="block text-xs text-slate-600">{r.scope}</span></> },
    { head: "Ülke / şehir", cell: (r) => `${r.country}, ${r.city}` },
    { head: "Durum", cell: (r) => { const s = listState(r); return <span className={`whitespace-nowrap rounded px-2 py-1 text-xs ${STATE_CLASS[s.label]}`}>{s.label}</span>; } },
    { head: "Neden", cell: (r) => listState(r).reason ?? "-" },
  ];
  return (
    <>
      <p className="mb-4 text-sm"><Link href="/saglayicilar/firmalar/yeni" className="inline-block rounded bg-slate-900 px-3 py-2 text-white">Yeni firma</Link></p>
      <ResponsiveTable rows={data ?? []} columns={columns} empty="Kayıtlı firma yok." />
    </>
  );
}

export default function CompaniesPage() {
  return <ProviderShell title="Firmalar"><CompaniesContent /></ProviderShell>;
}
