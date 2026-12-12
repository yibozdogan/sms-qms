// Yürürlükteki revizyonda denetim izli metin düzeltmesi: dosya ile veritabanındaki maddeleri karşılaştırır.
// Yalnız ayrıştırma hatası içindir; madde kümesi aynı kalmalı, yalnız başlık ve gövde düzeltilir. Veritabanına dokunmaz.
import type { RequirementInput } from "./file";

export type StoredRequirement = { ref: string; heading: string | null; body: string; parent_ref: string | null };

export type TextCorrection = {
  ref: string;
  old_heading: string | null;
  new_heading: string | null;
  old_body: string;
  new_body: string;
};

export type CorrectionPlan = { ok: true; changes: TextCorrection[] } | { ok: false; error: string };

export type CorrectionPayloadItem = { ref: string; heading: string | null; body: string; parent_ref: string | null };

export function correctionPayload(file: RequirementInput[]): CorrectionPayloadItem[] {
  return file.map((r) => ({ ref: r.ref, heading: r.heading ?? null, body: r.body, parent_ref: r.parent_ref ?? null }));
}

export function planCorrection(
  status: "draft" | "current" | "superseded",
  stored: StoredRequirement[],
  file: RequirementInput[],
): CorrectionPlan {
  if (status === "draft") {
    return { ok: false, error: "Revizyon taslak; metin düzeltmesi gerekmez. npm run import:regulation -- <dosya.json> --replace kullanın." };
  }
  if (status !== "current") {
    return { ok: false, error: `Revizyon ${status}; yalnız yürürlükteki revizyonun metni düzeltilebilir.` };
  }

  const byRef = new Map(stored.map((r) => [r.ref, r]));
  const fileRefs = new Set(file.map((r) => r.ref));
  const added = file.filter((r) => !byRef.has(r.ref)).map((r) => r.ref);
  const removed = stored.filter((r) => !fileRefs.has(r.ref)).map((r) => r.ref);
  if (added.length > 0 || removed.length > 0) {
    return {
      ok: false,
      error:
        "Madde kümesi veritabanındakiyle aynı değil; düzeltme madde ekleyemez, silemez, yeniden adlandıramaz." +
        (added.length > 0 ? `\n  Yalnız dosyada: ${added.join(", ")}` : "") +
        (removed.length > 0 ? `\n  Yalnız veritabanında: ${removed.join(", ")}` : "") +
        "\n  Mevzuat değiştiyse yeni revizyon olarak içe aktarın.",
    };
  }

  const parentChanged = file.filter((r) => (r.parent_ref ?? null) !== byRef.get(r.ref)!.parent_ref).map((r) => r.ref);
  if (parentChanged.length > 0) {
    return { ok: false, error: `Üst madde değişemez: ${parentChanged.join(", ")}` };
  }

  const changes: TextCorrection[] = [];
  for (const r of file) {
    const old = byRef.get(r.ref)!;
    const heading = r.heading ?? null;
    if (heading !== old.heading || r.body !== old.body) {
      changes.push({ ref: r.ref, old_heading: old.heading, new_heading: heading, old_body: old.body, new_body: r.body });
    }
  }
  return { ok: true, changes };
}
