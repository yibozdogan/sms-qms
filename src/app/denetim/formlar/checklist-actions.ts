"use server";

import { parseChecklistDocument, type ChecklistDocument } from "@/lib/audits/checklist-document";
import { DATE, FAILED, UUID, call, text, type ActionState } from "@/app/saglayicilar/action-helpers";

const MAX_BYTES = 200_000;

/** Seçilen belgeleri pasif revizyon olarak yükler; biri bozuksa veya veritabanı birini reddederse hiçbiri yüklenmez. */
export async function loadChecklists(_prev: ActionState, form: FormData): Promise<ActionState> {
  const files = form.getAll("belgeler").filter((f): f is File => f instanceof File && f.size > 0);
  if (files.length === 0) return { error: "Kontrol listesi dosyasını seçin." };
  const docs: ChecklistDocument[] = [];
  for (const file of files) {
    if (file.size > MAX_BYTES) return { error: `${file.name}: dosya kontrol listesi için çok büyük.` };
    let source: string;
    try {
      source = new TextDecoder("utf-8", { fatal: true }).decode(await file.arrayBuffer());
    } catch {
      return { error: `${file.name}: dosya UTF-8 olarak kaydedilmeli.` };
    }
    const parsed = parseChecklistDocument(source);
    if (!parsed.ok) return { error: `${file.name}: ${parsed.errors.slice(0, 3).join("; ")}.` };
    docs.push(parsed.doc);
  }
  const { error, ok } = await call("load_checklist_documents", { p: docs });
  return { error, ok };
}

export async function activateChecklist(_prev: ActionState, form: FormData): Promise<ActionState> {
  const id = text(form, "template_id");
  const day = text(form, "effective_on");
  if (!UUID.test(id)) return { error: FAILED };
  if (!DATE.test(day)) return { error: "Yürürlük tarihini seçin." };
  if (form.get("confirm") !== "on") return { error: "Listenin onaylandığını işaretleyin." };
  const { error, ok } = await call("activate_checklist_document", { p_template: id, p_effective_on: day, p_note: text(form, "note") });
  return { error, ok };
}
