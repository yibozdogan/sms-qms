// Türkçe Excel ';' ayırıcı ve UTF-8 BOM ile açar.
export type CsvValue = string | number | boolean | null | undefined;

function cell(v: CsvValue): string {
  if (v === null || v === undefined) return "";
  const s = String(v);
  // Formül enjeksiyonunu engelle (=, +, -, @ ile başlayan hücreler metin olarak kalır).
  const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
  return /[";\n\r]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}

export function toCsv(rows: CsvValue[][]): string {
  return "\uFEFF" + rows.map((r) => r.map(cell).join(";") + "\r\n").join("");
}
