"use client";

import { useActionState } from "react";
import { acceptSuggestions, type AcceptState } from "./actions";
import type { SectionSummary } from "@/lib/regulations/sections";

const initial: AcceptState = { error: null, accepted: null };

export function SuggestionPanel({
  revisionId,
  sections,
  canDecide,
}: {
  revisionId: string;
  sections: SectionSummary[];
  canDecide: boolean;
}) {
  const [state, action, pending] = useActionState(acceptSuggestions, initial);
  const total = sections.reduce((n, s) => n + s.ids.length, 0);

  return (
    <section aria-label="Uygulanabilirlik önerileri" className="mb-6 rounded border p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="font-semibold">Uygulanabilirlik önerileri</h2>
        {canDecide && (
          <form action={action}>
            <input type="hidden" name="revisionId" value={revisionId} />
            <input type="hidden" name="scope" value="all" />
            <button
              type="submit"
              disabled={pending || total === 0}
              aria-label={`Tüm uygulanabilirlik önerilerini onayla (${total})`}
              className="rounded bg-slate-900 px-3 py-1 text-sm text-white disabled:opacity-50"
            >
              Tüm önerileri onayla ({total})
            </button>
          </form>
        )}
      </div>
      <p className="mt-1 text-xs text-slate-600">
        Öneri karar değildir: onaylanana kadar madde &quot;Karar bekliyor&quot; kalır. Onay yalnızca karar bekleyen maddeleri etkiler; verilmiş kararlar değişmez.
      </p>
      {state.accepted !== null && !state.error && (
        <p role="status" className="mt-2 text-sm text-green-800">{state.accepted} madde karara bağlandı.</p>
      )}
      {state.error && <p role="alert" className="mt-2 text-sm text-red-700">{state.error}</p>}

      {sections.length === 0 ? (
        <p className="mt-3 text-sm text-slate-500">Onay bekleyen öneri yok.</p>
      ) : (
        <ul className="mt-3 divide-y text-sm">
          {sections.map((sec) => (
            <li key={sec.key} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span>
                <span className="font-medium">{sec.key}</span>
                <span className="ml-2 text-slate-600">
                  öneri bekleyen: {sec.ids.length}; uygulanır {sec.applicable} / uygulanmaz {sec.notApplicable}
                </span>
              </span>
              {canDecide && (
                <form action={action}>
                  <input type="hidden" name="revisionId" value={revisionId} />
                  <input type="hidden" name="scope" value="section" />
                  <input type="hidden" name="ids" value={JSON.stringify(sec.ids)} />
                  <button
                    type="submit"
                    disabled={pending || sec.ids.length === 0}
                    aria-label={`${sec.key} bölümünü onayla`}
                    className="rounded border px-2 py-1 text-xs disabled:opacity-50"
                  >
                    Bölümü onayla
                  </button>
                </form>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
