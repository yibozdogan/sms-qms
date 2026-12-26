// Kontrol listesi belgesini (CL-QM-018–021, .md) okur. Veritabanına dokunmaz; belge metni depoda tutulmaz.
export type ChecklistDocument = {
  code: string; revision: string; title: string; effective_on: string;
  items: { section: string; basis: string; question: string }[];
};
export type ParsedChecklist = { ok: true; doc: ChecklistDocument } | { ok: false; errors: string[] };

const HEADER = /^\|\s*No\s*\|\s*Dayanak\s*\|\s*Kontrol kalemi\s*\|/;
const cells = (line: string) => line.split("|").slice(1, -1).map((c) => c.trim());

/** Belgenin künyesini ve "### A. …" bölümlerindeki maddeleri çıkarır. Eksik veya atlanmış madde varsa hiçbir şey dönmez. */
export function parseChecklistDocument(source: string): ParsedChecklist {
  const lines = source.replace(/^\uFEFF/, "").split(/\r?\n/);
  const end = lines[0]?.trim() === "---" ? lines.findIndex((l, i) => i > 0 && l.trim() === "---") : -1;
  const meta = Object.fromEntries(lines.slice(1, Math.max(end, 1)).flatMap((l) => {
    const m = /^([a-z_]+):\s*"?(.*?)"?\s*$/.exec(l);
    return m ? [[m[1], m[2]]] : [];
  }));
  const errors: string[] = [];
  const code = meta.no ?? "";
  const day = /^(\d{2})\.(\d{2})\.(\d{4})$/.exec(meta.yururluk ?? "");
  const effective = day ? `${day[3]}-${day[2]}-${day[1]}` : "";
  if (!/^CL-QM-\d{3}$/.test(code)) errors.push("Belge numarası (no) CL-QM-000 biçiminde değil");
  if (!/^\d{2}$/.test(meta.rev ?? "")) errors.push("Revizyon (rev) iki haneli değil");
  if (!meta.ad_tr) errors.push("Belge adı (ad_tr) yok");
  if (!effective || new Date(`${effective}T00:00:00Z`).toISOString().slice(0, 10) !== effective) errors.push("Yürürlük tarihi (yururluk) GG.AA.YYYY değil");
  if (meta.dil !== "TR") errors.push("Türkçe belge yükleyin (dil: TR)");
  if (errors.length > 0) return { ok: false, errors };

  const items: ChecklistDocument["items"] = [];
  let section: string | null = null;
  let inTable = false;
  for (const line of lines.slice(end + 1)) {
    if (line.startsWith("#")) {
      section = /^### ([A-Z]\. .+)$/.exec(line.trim())?.[1] ?? null;
      inTable = false;
    } else if (!line.startsWith("|")) inTable = false;
    else if (HEADER.test(line)) inTable = true;
    else if (inTable && section && !/^[|\s:-]+$/.test(line)) {
      const [no, basis, question] = cells(line);
      const expected = `${code.slice(-3)}-${String(items.length + 1).padStart(2, "0")}`;
      if (no !== expected) errors.push(`${expected} beklenirken "${no}" geldi`);
      else if (!basis || !question) errors.push(`${no}: dayanak veya kontrol kalemi boş`);
      items.push({ section, basis: basis ?? "", question: question ?? "" });
    }
  }
  if (items.length === 0) errors.push("Belgede madde bulunamadı");
  return errors.length > 0 ? { ok: false, errors } : { ok: true, doc: { code, revision: meta.rev, title: meta.ad_tr, effective_on: effective, items } };
}
