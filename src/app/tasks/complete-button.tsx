"use client";

import { useActionState } from "react";
import { completeDueItem, type CompleteState } from "./actions";

const initialState: CompleteState = { error: null };

export function CompleteButton({ id, label }: { id: string; label: string }) {
  const [state, formAction, pending] = useActionState(completeDueItem, initialState);
  return (
    <form action={formAction} className="flex flex-col items-start gap-1">
      <input type="hidden" name="id" value={id} />
      <button type="submit" disabled={pending} className="rounded bg-slate-900 px-3 py-1 text-white disabled:opacity-50">
        {pending ? "Kaydediliyor…" : label}
      </button>
      {state.error && <p role="alert" className="text-xs text-red-700">{state.error}</p>}
    </form>
  );
}
