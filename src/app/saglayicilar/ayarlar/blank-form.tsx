"use client";

import { useRouter } from "next/navigation";
import { useState, type FormEvent } from "react";
import { createClient } from "@/lib/supabase/browser";
import { EVIDENCE_MAX_BYTES } from "@/lib/audits/evidence";
import { FileField } from "../fields";

/** Boş F-QM-012'nin güncel revizyonunu yükler; önceki dosyanın yerine geçer. */
export function BlankForm() {
  const router = useRouter();
  const [state, setState] = useState<{ busy: boolean; error?: string; ok?: boolean }>({ busy: false });
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const file = new FormData(form).get("belge");
    if (!(file instanceof File) || file.size === 0) return;
    if (file.size > EVIDENCE_MAX_BYTES) return setState({ busy: false, error: "Dosya 20 MB sınırını aşıyor." });
    setState({ busy: true });
    const { error } = await createClient().storage.from("provider-forms").upload("F-QM-012", file, { contentType: file.type, upsert: true, cacheControl: "0" });
    if (error) {
      console.error("boş form yüklenemedi:", error.message);
      return setState({ busy: false, error: "Form yüklenemedi. PDF veya Word dosyası seçin." });
    }
    form.reset();
    setState({ busy: false, ok: true });
    router.refresh();
  }
  return (
    <form onSubmit={submit} className="space-y-3">
      <FileField label="Yeni revizyon (PDF veya Word)" name="belge" required />
      <button type="submit" disabled={state.busy} className="rounded bg-slate-900 px-3 py-2 text-white disabled:opacity-50">{state.busy ? "Yükleniyor…" : "Boş formu yükle"}</button>
      {state.error && <p role="alert" className="text-red-700">{state.error}</p>}
      {state.ok && <p role="status" className="text-green-800">Boş form yüklendi.</p>}
    </form>
  );
}
