"use client";

import { useActionState } from "react";
import { applyBaselineDecisions, type ApplyState } from "./actions";

const initial: ApplyState = { error: null, result: null };

export function DecisionPanel({
  counts,
  conflicts,
}: {
  counts: { applicable: number; notApplicable: number; conflicts: number };
  conflicts: { belge: string; ref: string; href: string | null }[];
}) {
  const [state, action, pending] = useActionState(applyBaselineDecisions, initial);
  return (
    <section aria-label="Baseline kararları" className="mb-6 rounded border p-4 text-sm">
      <h2 className="font-semibold">Baseline uygulanabilirlik kararları</h2>
      <p className="mt-1 text-slate-600">
        Onaylanan analize göre: {counts.applicable} uygulanır, {counts.notApplicable} uygulanmaz (operasyon gereği uygulanmaz düzeltmeleri dahil),
        {counts.conflicts > 0 ? ` ${counts.conflicts} çelişki karar bekliyor.` : " Çelişkiler de karara bağlandı."} Düğme yalnız &quot;karar bekliyor&quot; maddelere yazar; verdiğin kararlar değişmez.
        Kararlar senin adınla ve bugünün tarihiyle kaydedilir.
      </p>
      <form action={action} className="mt-3 flex flex-wrap items-center gap-3">
        <label className="flex items-center gap-2">
          <input type="checkbox" name="confirm" value="evet" required /> Baseline kararlarını kendi kararım olarak onaylıyorum
        </label>
        <button type="submit" disabled={pending} className="rounded bg-slate-900 px-3 py-1 text-white disabled:opacity-50">
          {pending ? "Kaydediliyor…" : "Baseline kararlarını onayla"}
        </button>
      </form>
      {state.result && (
        <p role="status" className="mt-2 text-green-800">
          {state.result.accepted + state.result.overridden} madde karara bağlandı ({state.result.accepted} öneriyle aynı, {state.result.overridden} düzeltilmiş).
          {state.result.conflicts > 0 && ` ${state.result.conflicts} çelişki karar bekliyor.`}
        </p>
      )}
      {state.error && <p role="alert" className="mt-2 text-red-700">{state.error}</p>}
      {conflicts.length > 0 && (
        <details className="mt-3">
          <summary className="cursor-pointer">Karar bekleyen çelişkiler ({conflicts.length})</summary>
          <ul className="mt-2 columns-2 text-xs md:columns-3">
            {conflicts.map((c) => (
              <li key={`${c.belge}|${c.ref}`}>
                {c.href ? <a href={c.href} className="hover:underline">{c.belge} · {c.ref}</a> : `${c.belge} · ${c.ref}`}
              </li>
            ))}
          </ul>
        </details>
      )}
    </section>
  );
}
