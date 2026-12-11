"use client";

import { useActionState } from "react";
import { activateRevision, completeReview, type ActionState } from "./actions";

const initial: ActionState = { error: null };

export function ActivateRevision({
  revisionId,
  aiPending,
  reviewOpen,
  accepted,
}: {
  revisionId: string;
  aiPending: number;
  reviewOpen: number;
  accepted: number;
}) {
  const [state, action, pending] = useActionState(activateRevision, initial);
  return (
    <form action={action} className="flex flex-col items-start gap-1">
      <input type="hidden" name="revisionId" value={revisionId} />
      <button
        type="submit"
        disabled={pending || aiPending > 0 || reviewOpen > 0 || accepted === 0}
        className="rounded bg-slate-900 px-3 py-1 text-white disabled:opacity-50"
      >
        {pending ? "Kaydediliyor…" : "Yürürlüğe al"}
      </button>
      {aiPending > 0 && <p className="text-xs text-slate-600">{aiPending} madde ajan kontrolü bekliyor.</p>}
      {reviewOpen > 0 && <p className="text-xs text-slate-600">Önce incelemedeki {reviewOpen} madde doğrulanmalı veya reddedilmeli.</p>}
      {accepted === 0 && <p className="text-xs text-slate-600">Kabul edilmiş madde yok.</p>}
      {state.error && <p role="alert" className="text-xs text-red-700">{state.error}</p>}
    </form>
  );
}

export function CompleteReview({ revisionId }: { revisionId: string }) {
  const [state, action, pending] = useActionState(completeReview, initial);
  return (
    <form action={action} className="flex flex-col items-start gap-1">
      <input type="hidden" name="revisionId" value={revisionId} />
      <button type="submit" disabled={pending} className="rounded bg-orange-700 px-3 py-1 text-white disabled:opacity-50">
        {pending ? "Kaydediliyor…" : "İncelemeyi tamamla"}
      </button>
      {state.error && <p role="alert" className="text-xs text-red-700">{state.error}</p>}
    </form>
  );
}
