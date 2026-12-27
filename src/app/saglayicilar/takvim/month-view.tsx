import Link from "next/link";
import { formatDate } from "@/lib/format";
import { PHASE_LABEL, PURPOSE_LABEL, auditPhase, type AuditRow } from "@/lib/providers/audits";
import { WEEKDAYS, monthTitle, monthWeeks } from "@/lib/providers/calendar";
import type { Deadline } from "@/lib/providers/overview";
import { PHASE_CLASS } from "../audit-table";

type Entry = { key: string; href: string; name: string; kind: string; className: string };

/** Son tarih çerçeveli, denetim dolguludur; geçmiş son tarih kırmızı çerçevelidir. */
export const deadlineClass = (day: string, today: string) => `border-2 bg-white text-slate-900 ${day < today ? "border-red-700" : "border-amber-700"}`;

/** Ay takvimi: denetimler yapıldığı veya planlandığı günde, son tarihler kendi gününde durur. Dar ekranda günlerde renkli işaret, altta liste görünür. */
export function MonthView({ month, today, audits, deadlines, holidays }: {
  month: string; today: string; audits: AuditRow[]; deadlines: Deadline[]; holidays: { day: string; name: string }[];
}) {
  const entries = Map.groupBy([
    ...audits.map((a) => {
      const phase = auditPhase(a, today);
      return { day: a.performed_on ?? a.planned_date, key: a.id, href: `/denetim/${a.id}`, name: a.title, kind: `${PURPOSE_LABEL[a.purpose]}, ${PHASE_LABEL[phase]}`, className: PHASE_CLASS[phase] };
    }),
    ...deadlines.map((d) => ({ day: d.day, key: d.key, href: d.href, name: d.firm, kind: `${d.what}${d.day < today ? " (geçti)" : ""}`, className: deadlineClass(d.day, today) })),
  ] satisfies (Entry & { day: string })[], (e) => e.day);
  const holidayOf = new Map(holidays.map((h) => [h.day, h.name]));
  const monthDays = monthWeeks(month).flat().filter((d): d is string => d !== null);

  return (
    <>
      <table className="w-full table-fixed border-collapse">
        <caption className="sr-only">{monthTitle(month)} denetim takvimi</caption>
        <thead><tr>{WEEKDAYS.map((d) => <th key={d} scope="col" className="border p-1 text-xs">{d}</th>)}</tr></thead>
        <tbody>
          {monthWeeks(month).map((week, w) => (
            <tr key={w}>
              {week.map((day, i) => {
                const holiday = day ? holidayOf.get(day) : undefined;
                return (
                  <td key={i} className={`h-14 border p-1 align-top sm:h-24 ${!day || i > 4 || holiday ? "bg-slate-50" : ""}`}>
                    {day && (
                      <>
                        <span aria-current={day === today ? "date" : undefined} className={`inline-block min-w-6 rounded text-center text-xs ${day === today ? "bg-slate-900 px-1 font-semibold text-white" : ""}`}>{Number(day.slice(8))}</span>
                        {holiday && <span className="block truncate text-xs text-slate-600" title={holiday}>{holiday}</span>}
                        <div className="mt-1 space-y-1">
                          {(entries.get(day) ?? []).map((e) => (
                            <div key={e.key}>
                              <span aria-hidden className={`block h-2 rounded sm:hidden ${e.className}`} />
                              <Link href={e.href} title={`${e.name}: ${e.kind}`} className={`hidden rounded px-1 py-1 text-xs sm:block ${e.className}`}>
                                <span className="block truncate font-medium">{e.name}</span><span className="block">{e.kind}</span>
                              </Link>
                            </div>
                          ))}
                        </div>
                      </>
                    )}
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>
      {!monthDays.some((d) => entries.has(d)) && <p className="mt-2 text-slate-600">Bu ay denetim veya son tarih yok.</p>}
      <ul className="mt-3 space-y-1 sm:hidden">
        {monthDays.filter((d) => holidayOf.has(d)).map((d) => <li key={d} className="py-1 text-slate-600">{formatDate(d)} Tatil: {holidayOf.get(d)}</li>)}
        {monthDays.flatMap((day) => (entries.get(day) ?? []).map((e) => (
          <li key={e.key} className="py-1"><Link href={e.href} className="underline">{formatDate(day)} {e.name}</Link> <span className={`rounded px-2 py-0.5 text-xs ${e.className}`}>{e.kind}</span></li>
        )))}
      </ul>
    </>
  );
}
