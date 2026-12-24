import type { ReactNode } from "react";

export type Column<T> = { head: string; cell: (row: T) => ReactNode };

/** Geniş ekranda tablo, telefonda kart listesi. İlk sütun kartın başlığıdır. */
export function ResponsiveTable<T extends { id: string }>({ rows, columns, empty }: { rows: T[]; columns: Column<T>[]; empty: string }) {
  if (rows.length === 0) return <p className="text-slate-600">{empty}</p>;
  const [first, ...rest] = columns;
  return (
    <>
      <table className="hidden w-full text-left text-sm md:table">
        <thead><tr className="border-b">{columns.map((c) => <th key={c.head} scope="col" className="py-2 pr-3">{c.head}</th>)}</tr></thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id} className="border-b align-top">{columns.map((c) => <td key={c.head} className="py-2 pr-3">{c.cell(r)}</td>)}</tr>
          ))}
        </tbody>
      </table>
      <ul className="space-y-3 md:hidden">
        {rows.map((r) => (
          <li key={r.id} className="rounded border p-3 text-sm">
            <div className="mb-2 font-medium">{first.cell(r)}</div>
            <dl className="grid grid-cols-[8rem_1fr] gap-x-3 gap-y-1">
              {rest.map((c) => <div key={c.head} className="contents"><dt className="text-slate-600">{c.head}</dt><dd>{c.cell(r)}</dd></div>)}
            </dl>
          </li>
        ))}
      </ul>
    </>
  );
}
