"use client";

import { startTransition, useActionState, useRef, useSyncExternalStore, type FormEvent, type ReactNode } from "react";
import { createClient } from "@/lib/supabase/browser";
import { EVIDENCE_MAX_BYTES } from "@/lib/audits/evidence";
import { PROVIDER_BUCKET, providerDocumentPath } from "@/lib/providers/documents";
import type { ActionState } from "./action-helpers";

const subscribeNever = () => () => {};

// Dosyalı form: seçilen dosyaları önce özel depoya yükler, sonra yalnız yol ve adlarını sunucu işlemine verir.
// Yükleme yarıda kalırsa işlem hiç çağrılmaz, belge kaydı oluşmaz. Hata olursa yazılanlar formda kalır.
export function ProviderForm({ action, providerId, children, okText, submitLabel }: {
  action: (form: FormData) => Promise<ActionState>;
  providerId?: string;
  children: ReactNode;
  okText?: string;
  submitLabel: string;
}) {
  const ref = useRef<HTMLFormElement>(null);
  // Sayfa hazır olmadan gönderilen form yazılanları adres satırına taşır; o ana kadar kapalıdır.
  const ready = useSyncExternalStore(subscribeNever, () => true, () => false);

  async function run(_prev: ActionState, form: FormData): Promise<ActionState> {
    const supabase = createClient();
    for (const [key, value] of [...form.entries()]) {
      if (!(value instanceof File)) continue;
      form.delete(key);
      if (value.size === 0) continue;
      if (!providerId) return { error: "Dosya yüklenemedi." };
      if (value.size > EVIDENCE_MAX_BYTES) return { error: `"${value.name}" 20 MB sınırını aşıyor.` };
      const path = providerDocumentPath(providerId, value.name, crypto.randomUUID().slice(0, 8));
      const { error } = await supabase.storage.from(PROVIDER_BUCKET).upload(path, value, { contentType: value.type || undefined, upsert: false });
      if (error) {
        console.error("belge yükleme başarısız:", error.message);
        return { error: `"${value.name}" yüklenemedi. Dosya türü desteklenmiyor olabilir (fotoğraf, PDF, Word, Excel, metin).` };
      }
      form.set(`${key}_path`, path);
      form.set(`${key}_name`, value.name);
    }
    const result = await action(form);
    if (result.ok) ref.current?.reset();
    return result;
  }

  const [state, submit, pending] = useActionState(run, { error: null });

  function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = new FormData(e.currentTarget);
    startTransition(() => submit(form));
  }

  return (
    <form ref={ref} onSubmit={onSubmit} className="space-y-3 text-sm">
      <fieldset disabled={pending || !ready} className="space-y-3">
        {children}
        <button type="submit" className="rounded bg-slate-900 px-3 py-2 text-white disabled:opacity-50">{pending ? "Kaydediliyor…" : submitLabel}</button>
      </fieldset>
      {state.error && <p role="alert" className="text-red-700">{state.error}</p>}
      {state.ok && okText && <p role="status" className="text-green-800">{okText}</p>}
    </form>
  );
}
