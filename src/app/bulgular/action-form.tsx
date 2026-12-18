"use client";

import { useActionState, type ReactNode } from "react";
import type { ActionState } from "./actions";

const initial: ActionState = { error: null };

// Sunucu işlemine bağlı form: bekleme sırasında düğmeleri pasifleştirir, veritabanının Türkçe hata mesajını gösterir.
export function ActionForm({
  action,
  children,
  okText,
  className,
}: {
  action: (prev: ActionState, formData: FormData) => Promise<ActionState>;
  children: ReactNode;
  okText?: string;
  className?: string;
}) {
  const [state, formAction, pending] = useActionState(action, initial);
  return (
    <form action={formAction} className={className?.split(" ").includes("inline") ? "inline" : "space-y-2"}>
      <fieldset disabled={pending} className={className ?? "space-y-3"}>
        {children}
      </fieldset>
      {pending && <p className="text-xs text-slate-500">Kaydediliyor…</p>}
      {state.error && <p role="alert" className="text-sm text-red-700">{state.error}</p>}
      {state.ok && okText && <p role="status" className="text-sm text-green-800">{okText}</p>}
    </form>
  );
}
