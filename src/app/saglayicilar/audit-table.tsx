import Link from "next/link";
import { formatDate } from "@/lib/format";
import { AUDIT_STATUS_LABEL } from "@/lib/audits/labels";
import { PHASE_LABEL, PURPOSE_LABEL, auditPhase, type AuditRow, type Phase } from "@/lib/providers/audits";
import { METHOD_LABEL } from "@/lib/providers/labels";
import { ResponsiveTable, type Column } from "./table";

export const PHASE_CLASS: Record<Phase, string> = {
  planlandi: "bg-slate-200 text-slate-900",
  suruyor: "bg-blue-100 text-blue-900",
  tamamlandi: "bg-green-100 text-green-900",
  gecikti: "bg-red-100 text-red-900",
  iptal: "bg-white text-slate-600 border",
};

/** Denetim listesi: takvimin altı, Denetimler ekranı ve firma sayfası aynı sütunları kullanır. */
export function AuditTable({ rows, today, empty }: { rows: AuditRow[]; today: string; empty: string }) {
  const columns: Column<AuditRow>[] = [
    { head: "Rapor no", cell: (a) => <Link href={`/denetim/${a.id}`} className="whitespace-nowrap underline">{a.number}</Link> },
    { head: "Firma", cell: (a) => a.title },
    { head: "Tür", cell: (a) => PURPOSE_LABEL[a.purpose] },
    { head: "Yöntem", cell: (a) => METHOD_LABEL[a.method] },
    { head: "Planlanan", cell: (a) => formatDate(a.planned_date) },
    { head: "Yapılan", cell: (a) => formatDate(a.performed_on) },
    { head: "Denetçi", cell: (a) => a.lead_auditor_name },
    { head: "Durum", cell: (a) => {
      const phase = auditPhase(a, today);
      return <span className={`inline-block rounded px-2 py-1 text-xs ${PHASE_CLASS[phase]}`}>{phase === "gecikti" ? PHASE_LABEL.gecikti : AUDIT_STATUS_LABEL[a.status]}</span>;
    } },
  ];
  return <ResponsiveTable rows={rows} columns={columns} empty={empty} />;
}
