// Genel bakışın saf hesapları: bekleyen kararlar ve önümüzdeki 90 gün. Veritabanına dokunmaz.
import { PURPOSE_LABEL, planPurposes, type AuditRow } from "./audits";
import { monthTitle } from "./calendar";
import type { RegisterRow, Suggestion } from "./labels";

export type OpenItem = { source_table: string; source_id: string; due_date: string };
export type Decision = { key: string; question: string; firm: string; reasons: string[]; due: string; href: string };

const page = (r: RegisterRow, hash = "") => `/saglayicilar/firmalar/${r.provider_id}?hizmet=${r.id}${hash}`;
const firmOf = (r: RegisterRow) => (r.station ? `${r.name}, ${r.station}` : r.name);

/** Kişinin Görevlerim'deki açık işlerinden karar isteyenler; en yakın gün önce. */
export function pendingDecisions(items: OpenItem[], rows: RegisterRow[], suggestions: Suggestion[], reports: Pick<AuditRow, "id" | "number" | "title">[]): Decision[] {
  return items.flatMap((i): Decision[] => {
    const base = { key: `${i.source_table}:${i.source_id}`, due: i.due_date };
    if (i.source_table === "provider_suggestions") {
      const row = rows.find((r) => r.id === i.source_id);
      const s = suggestions.find((x) => x.service_id === i.source_id);
      return row && s ? [{ ...base, question: s.question, firm: firmOf(row), reasons: s.reasons.map((r) => r.reason), href: page(row, "#karar") }] : [];
    }
    if (i.source_table === "provider_status_events") {
      const row = rows.find((r) => r.last_event_id === i.source_id && r.awaits_operation_decision);
      return row ? [{ ...base, question: "Operasyon nasıl sürsün?", firm: firmOf(row), reasons: row.status_note ? [row.status_note] : [], href: page(row) }] : [];
    }
    if (i.source_table === "provider_approvals") {
      // Süresi dolmuş ve henüz teyit edilmemiş onay; belgenin gelmesi ayrıca beklenir.
      const row = rows.find((r) => r.blocks.includes(`onay_suresi:${i.source_id}`));
      const a = row?.approvals.find((x) => x.id === i.source_id);
      return row && a ? [{ ...base, question: "Onay hâlâ geçerli mi?", firm: firmOf(row), reasons: [`${a.name} (${a.authority}) süresi doldu`], href: page(row) }] : [];
    }
    if (i.source_table === "provider_audits") {
      const a = reports.find((x) => x.id === i.source_id);
      return a ? [{ ...base, question: "Denetim raporu onaylansın mı?", firm: a.title, reasons: [a.number], href: `/denetim/${a.id}` }] : [];
    }
    return [];
  }).sort((a, b) => a.due.localeCompare(b.due) || a.firm.localeCompare(b.firm, "tr"));
}

export type DeadlineKind = "denetim" | "onay" | "sozlesme" | "takip" | "bulgu";
/** Yıl takviminin dar kutusunda günün altına sığan ad. */
export const DEADLINE_SHORT: Record<DeadlineKind, string> = { denetim: "Denetim", onay: "Onay", sozlesme: "Sözl.", takip: "Takip", bulgu: "Bulgu" };
export type Deadline = { key: string; service_id: string; kind: DeadlineKind; day: string; what: string; firm: string; href: string };
export type OpenFinding = { id: string; number: string; provider_service_id: string; provider_name: string | null; due_date: string | null };
type Upcoming = Pick<Deadline, "key" | "day" | "what" | "firm" | "href">;
export type DeadlineGroup = { title: string; late: boolean; items: Upcoming[] };

const addDays = (day: string, n: number) => new Date(Date.parse(`${day}T00:00:00Z`) + n * 86_400_000).toISOString().slice(0, 10);

/** Bütün son tarihler: denetim, zorunlu onay, sözleşme, takip ve açık bulgu. Genel bakış ve takvim aynı listeyi kullanır. */
export function deadlines(rows: RegisterRow[], findings: OpenFinding[]): Deadline[] {
  const active = rows.filter((r) => r.status === "onayli" || r.status === "kosullu" || r.status === "askida");
  return [
    ...active.flatMap((r) => {
      const dates: [string, DeadlineKind, string | null, string][] = [
        [`${r.id}:denetim`, "denetim", r.next_evaluation_on, "Denetimin son günü"],
        ...r.approvals.filter((a) => a.required).map((a): [string, DeadlineKind, string | null, string] => [a.id, "onay", a.valid_until, `${a.name} (${a.authority}) süresi bitiyor`]),
        [`${r.id}:sozlesme`, "sozlesme", r.contract_ends_on, "Sözleşme bitiyor"],
        [`${r.id}:takip`, "takip", r.follow_up_on, "Koşullu devamın takip günü"],
      ];
      return dates.flatMap(([key, kind, day, what]) => (day ? [{ key, service_id: r.id, kind, day, what, firm: firmOf(r), href: page(r) }] : []));
    }),
    ...findings.flatMap((f) => (f.due_date ? [{ key: f.id, service_id: f.provider_service_id, kind: "bulgu" as const, day: f.due_date, what: `${f.number} kapatma süresi`, firm: f.provider_name ?? "-", href: `/bulgular/${f.id}` }] : [])),
  ];
}

/** Gecikenler ve önümüzdeki 90 gün: önce gecikenler, sonra ay ay. audits ve findings yalnız açık kayıtlardır. */
export function upcoming(rows: RegisterRow[], audits: AuditRow[], findings: OpenFinding[], today: string): DeadlineGroup[] {
  const planned = new Set(audits.filter((a) => a.purpose === "ilk" || a.purpose === "periyodik").map((a) => a.provider_service_id));
  const all: Upcoming[] = [
    // Yapılmış ama raporu bekleyen denetim, planlanan günü geçti diye gecikmiş sayılmaz.
    ...audits.filter((a) => a.status === "planlandi").map((a) => ({ key: a.id, day: a.planned_date, what: `Planlı denetim: ${PURPOSE_LABEL[a.purpose]}`, firm: a.title, href: `/denetim/${a.id}` })),
    // Denetim planlandıysa son günü yerine planı görünür.
    ...deadlines(rows, findings).filter((d) => d.kind !== "denetim" || !planned.has(d.service_id))
      .map((d) => (d.kind === "denetim" ? { ...d, what: "Denetimin son günü, planlanmadı", href: `/saglayicilar/takvim?planla=${d.service_id}#planla` } : d)),
  ];
  const last = addDays(today, 90);
  const sorted = all.filter((d) => d.day <= last).sort((a, b) => a.day.localeCompare(b.day) || a.firm.localeCompare(b.firm, "tr"));
  const late = sorted.filter((d) => d.day < today);
  const months = Map.groupBy(sorted.filter((d) => d.day >= today), (d) => d.day.slice(0, 7));
  return [...(late.length > 0 ? [{ title: "Gecikenler", late: true, items: late }] : []), ...[...months].map(([m, items]) => ({ title: monthTitle(m), late: false, items }))];
}

export type YearRow = { key: string; service: RegisterRow; audit: AuditRow | null; dates: Deadline[] };
const auditDay = (a: AuditRow) => a.performed_on ?? a.planned_date;

/**
 * Yıl takviminin satırları: her planlı denetim bir satırdır, erken olan önce. Firmanın son tarihleri ilk denetiminin satırında bir kez durur.
 * O yıl denetimi olmayan firmalar, listede oldukları veya bir son tarihleri bulunduğu sürece sonda gelir.
 */
export function yearRows(year: number, rows: RegisterRow[], audits: AuditRow[], dates: Deadline[]): YearRow[] {
  const inYear = (day: string) => day.startsWith(`${year}-`);
  const service = new Map(rows.map((r) => [r.id, r]));
  const datesOf = Map.groupBy(dates.filter((d) => inYear(d.day)), (d) => d.service_id);
  const seen = new Set<string>();
  const planned = audits.filter((a) => inYear(auditDay(a))).sort((a, b) => auditDay(a).localeCompare(auditDay(b)) || a.title.localeCompare(b.title, "tr"))
    .flatMap((audit): YearRow[] => {
      const r = service.get(audit.provider_service_id);
      if (!r) return [];
      const first = !seen.has(r.id);
      seen.add(r.id);
      return [{ key: audit.id, service: r, audit, dates: first ? datesOf.get(r.id) ?? [] : [] }];
    });
  const rest = rows.filter((r) => !seen.has(r.id) && (datesOf.has(r.id) || (planPurposes(r).length > 0 && r.status !== null)));
  return [...planned, ...rest.map((r) => ({ key: r.id, service: r, audit: null, dates: datesOf.get(r.id) ?? [] }))];
}
