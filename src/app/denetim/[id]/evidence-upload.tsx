"use client";

import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/browser";
import { EVIDENCE_ACCEPT, EVIDENCE_BUCKET, EVIDENCE_MAX_BYTES, evidencePath } from "@/lib/audits/evidence";
import { recordEvidence } from "../actions";

// İsteğe bağlı kanıt dosyası: tarayıcıdan özel Storage kovasına yüklenir, ardından satıra kaydedilir.
export function EvidenceUpload({ auditId, itemId }: { auditId: string; itemId: string }) {
  const input = useRef<HTMLInputElement>(null);
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function upload(files: FileList | null) {
    setError(null);
    const list = Array.from(files ?? []);
    if (list.length === 0) return;
    const tooBig = list.find((f) => f.size > EVIDENCE_MAX_BYTES);
    if (tooBig) {
      setError(`"${tooBig.name}" 20 MB sınırını aşıyor.`);
      return;
    }
    setBusy(true);
    const supabase = createClient();
    for (const f of list) {
      const path = evidencePath(auditId, itemId, f.name, crypto.randomUUID().slice(0, 8));
      const up = await supabase.storage.from(EVIDENCE_BUCKET).upload(path, f, { contentType: f.type || undefined, upsert: false });
      if (up.error) {
        console.error("kanıt yükleme başarısız:", up.error.message);
        setError(`"${f.name}" yüklenemedi. Dosya türü desteklenmiyor olabilir (fotoğraf, PDF, Word, Excel, metin).`);
        break;
      }
      const rec = await recordEvidence({ auditId, itemId, path, fileName: f.name, size: f.size, contentType: f.type });
      if (rec.error) {
        setError(rec.error);
        break;
      }
    }
    setBusy(false);
    if (input.current) input.current.value = "";
    router.refresh();
  }

  return (
    <div className="mt-2 text-xs">
      <input ref={input} type="file" multiple accept={EVIDENCE_ACCEPT} className="hidden" onChange={(e) => upload(e.target.files)} />
      <button type="button" disabled={busy} onClick={() => input.current?.click()} className="rounded border px-2 py-0.5 disabled:opacity-50">
        {busy ? "Yükleniyor…" : "Kanıt ekle (isteğe bağlı)"}
      </button>
      {error && <span role="alert" className="ml-2 text-red-700">{error}</span>}
    </div>
  );
}
