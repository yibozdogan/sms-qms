"use client";

import { startTransition, useActionState, useEffect, useRef, type FormEvent, type ReactNode } from "react";
import type { ActionState } from "./actions";

const initial: ActionState = { error: null };

// Sunucu işlemine bağlı form: bekleme sırasında düğmeleri pasifleştirir, veritabanının Türkçe hata mesajını gösterir.
export function ActionForm({
  action,
  children,
  okText,
  className,
  keepValues,
}: {
  action: (prev: ActionState, formData: FormData) => Promise<ActionState>;
  children: ReactNode;
  okText?: string;
  className?: string;
  keepValues?: boolean; // Düzenleme formu: başarılı kayıttan sonra da alanlar boşaltılmaz.
}) {
  const [state, formAction, pending] = useActionState(action, initial);
  const ref = useRef<HTMLFormElement>(null);
  const handled = useRef(state);

  // Alanlar yalnız yeni bir başarılı sonuçta boşalır (gizlenip geri gelen sayfada effect yeniden çalışır).
  useEffect(() => {
    if (handled.current === state) return;
    handled.current = state;
    if (state.ok && !keepValues) ref.current?.reset();
  }, [state, keepValues]);

  // React 19, `action` ile gönderilen formu hata dönse de sıfırlar; preventDefault bunu engeller.
  // `action` yine de durur: JavaScript yüklenmeden gönderim POST ile sunucu işlemine gider.
  function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const data = new FormData(e.currentTarget, (e.nativeEvent as SubmitEvent).submitter);
    startTransition(() => formAction(data));
  }

  return (
    <form ref={ref} action={formAction} onSubmit={onSubmit} className={className?.split(" ").includes("inline") ? "inline" : "space-y-2"}>
      <fieldset disabled={pending} className={className ?? "space-y-3"}>
        {children}
      </fieldset>
      {pending && <p className="text-xs text-slate-500">Kaydediliyor…</p>}
      {state.error && <p role="alert" className="text-sm text-red-700">{state.error}</p>}
      {state.ok && okText && <p role="status" className="text-sm text-green-800">{okText}</p>}
    </form>
  );
}
