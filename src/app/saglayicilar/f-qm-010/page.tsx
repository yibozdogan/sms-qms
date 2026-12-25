import { Suspense } from "react";
import Link from "next/link";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { F_QM_010_COLUMNS, fqm010Rows } from "@/lib/providers/f-qm-010";
import type { RegisterRow } from "@/lib/providers/labels";
import { PrintButton } from "@/app/denetim/[id]/rapor/print-button";
import { requireFull } from "../session";

async function FormContent() {
  const { supabase } = await requireFull();
  const { data, error } = await supabase.from("provider_register").select("*").order("name").returns<RegisterRow[]>();
  if (error) {
    console.error("provider_register sorgusu başarısız:", error.message);
    return <p className="text-red-700">Form yüklenemedi, sayfayı yenileyin.</p>;
  }
  return (
    <article>
      <style>{"@page { size: A3 landscape; margin: 8mm; }"}</style>
      <div className="mb-4 flex items-center justify-between text-sm print:hidden">
        <Link href="/saglayicilar/onayli" className="underline">← Onaylı liste</Link>
        <PrintButton />
      </div>
      <h1 className="text-lg font-semibold">F-QM-010 Onaylı Hizmet Sağlayıcı Listesi</h1>
      <p className="mb-3 text-xs">Düzenleme tarihi: {formatDate(istanbulToday())}</p>
      <div className="overflow-x-auto print:overflow-visible print:pr-px">
        <table className="w-full border-collapse text-left text-[8px] leading-tight">
          <thead><tr>{F_QM_010_COLUMNS.map((c) => <th key={c} scope="col" className="border border-slate-500 bg-slate-100 p-1 align-top">{c}</th>)}</tr></thead>
          <tbody>
            {fqm010Rows(data ?? []).map((row) => (
              <tr key={row[0]} className="break-inside-avoid">{row.map((v, i) => <td key={F_QM_010_COLUMNS[i]} className="whitespace-pre-line border border-slate-500 p-1 align-top">{v}</td>)}</tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="mt-8 grid max-w-xl grid-cols-2 gap-8 text-xs">
        <p>Emniyet ve Uyumluluk İzleme Direktörü<br />Ad soyad, tarih, imza:</p>
        <p>Sorumlu Müdür<br />Ad soyad, tarih, imza:</p>
      </div>
    </article>
  );
}

export default function Fqm010Page() {
  return (
    <main className="p-6 print:p-0">
      <Suspense fallback={<p className="text-slate-600">Yükleniyor…</p>}><FormContent /></Suspense>
    </main>
  );
}
