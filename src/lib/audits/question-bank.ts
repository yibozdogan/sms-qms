// Kontrol formu soru bankası dosyası (regulations/checklists/*.json). Veritabanına dokunmaz.
export type BankRef = { authority: string; regulation: string; ref: string; note?: string };
export type BankQuestion = {
  key: string;
  topic: string;
  section?: string;
  sort_order: number;
  question: string;
  checkpoints?: string;
  evidence?: string;
  refs: BankRef[];
};
export type BankFile = { title: string; source?: string; questions: BankQuestion[] };
export type BankValidation = { ok: true; value: BankFile } | { ok: false; errors: string[] };

const CODE = /^[A-Z0-9-]+$/;

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}
function isText(v: unknown): v is string {
  return typeof v === "string" && v.trim() !== "";
}
function optText(v: unknown): boolean {
  return v === undefined || v === null || typeof v === "string";
}

export function refKey(r: Pick<BankRef, "authority" | "regulation" | "ref">): string {
  return `${r.authority}|${r.regulation}|${r.ref}`;
}

export function validateBankFile(raw: unknown): BankValidation {
  if (!isObject(raw)) return { ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] };
  const errors: string[] = [];
  if (!isText(raw.title)) errors.push("title zorunlu");
  if (!Array.isArray(raw.questions) || raw.questions.length === 0) {
    errors.push("questions boş olmayan bir dizi olmalı");
    return { ok: false, errors };
  }
  const keys = new Set<string>();
  const orders = new Set<string>();
  raw.questions.forEach((q: unknown, i: number) => {
    const at = `questions[${i}]`;
    if (!isObject(q)) {
      errors.push(`${at}: nesne olmalı`);
      return;
    }
    const label = isText(q.key) ? q.key : at;
    if (!isText(q.key) || !CODE.test(q.key)) errors.push(`${at}: key büyük harf, rakam ve tireden oluşmalı`);
    else if (keys.has(q.key)) errors.push(`${label}: key tekrar ediyor`);
    else keys.add(q.key);
    if (!isText(q.topic) || !CODE.test(q.topic)) errors.push(`${label}: topic büyük harf, rakam ve tireden oluşmalı`);
    if (!Number.isInteger(q.sort_order) || (q.sort_order as number) < 1) errors.push(`${label}: sort_order pozitif tam sayı olmalı`);
    else if (orders.has(`${q.topic}|${q.sort_order}`)) errors.push(`${label}: aynı konuda sort_order tekrar ediyor`);
    else orders.add(`${q.topic}|${q.sort_order}`);
    if (!isText(q.question)) errors.push(`${label}: question zorunlu`);
    if (!optText(q.section) || !optText(q.checkpoints) || !optText(q.evidence)) errors.push(`${label}: section, checkpoints ve evidence metin olmalı`);
    if (!Array.isArray(q.refs) || q.refs.length === 0) {
      errors.push(`${label}: en az bir referans gerekli`);
      return;
    }
    const seen = new Set<string>();
    q.refs.forEach((r: unknown, j: number) => {
      if (!isObject(r) || !isText(r.authority) || !isText(r.regulation) || !isText(r.ref) || !optText(r.note)) {
        errors.push(`${label}.refs[${j}]: authority, regulation ve ref zorunlu`);
        return;
      }
      const k = refKey(r as BankRef);
      if (seen.has(k)) errors.push(`${label}: ${r.regulation} ${r.ref} iki kez anılmış`);
      seen.add(k);
    });
  });
  return errors.length ? { ok: false, errors } : { ok: true, value: raw as unknown as BankFile };
}

/** Kütüphanede bulunmayan referanslar (bilinen = refKey kümesi). */
export function missingRefs(file: BankFile, known: Set<string>): string[] {
  const out: string[] = [];
  for (const q of file.questions) {
    for (const r of q.refs) if (!known.has(refKey(r))) out.push(`${q.key}: ${r.authority} ${r.regulation} ${r.ref}`);
  }
  return out;
}
