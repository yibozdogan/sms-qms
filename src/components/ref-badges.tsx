// Kontrol formu sorusunun altında mevzuat referansları (otorite, mevzuat kodu, madde; varsa yetki alanına özel not).
export type RefBadge = { key: string; label: string; authority?: string | null; note?: string | null; stale?: boolean };

type NestedRef = { sort_order: number; note: string | null; requirement: { ref: string; revision: { regulation: { code: string } } } | null };

/** Denetim satırının kopyalanmış referanslarını rozet listesine çevirir. */
export function auditRefs(refs: NestedRef[] | null | undefined): RefBadge[] {
  return [...(refs ?? [])]
    .sort((a, b) => a.sort_order - b.sort_order)
    .filter((r) => r.requirement)
    .map((r) => ({ key: `${r.sort_order}`, label: `${r.requirement!.revision.regulation.code} ${r.requirement!.ref}`, note: r.note }));
}

export function RefBadges({ refs }: { refs: RefBadge[] }) {
  if (refs.length === 0) return <p className="text-xs text-slate-600">Referans yok</p>;
  return (
    <ul className="mt-1 flex flex-wrap gap-1 text-xs">
      {refs.map((r) => (
        <li key={r.key} className={`rounded px-1 ${r.stale ? "bg-amber-100 text-amber-900" : "bg-slate-100"}`}
          title={r.stale ? "Madde eski revizyonda: referansı gözden geçirin" : undefined}>
          {r.authority ? <span className="text-slate-500">{r.authority} · </span> : null}
          {r.label}
          {r.stale ? " (eski revizyon)" : ""}
          {r.note ? <span className="text-slate-600"> — {r.note}</span> : null}
        </li>
      ))}
    </ul>
  );
}
