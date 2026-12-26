import { describe, expect, it } from "vitest";
import { parseChecklistDocument } from "./checklist-document";

// Uydurma belge: gerçek listelerin metni bu depoya konmaz.
const row = (no: string, basis = "Dayanak; sözleşme", question = "Kayıt var mı?") => `| ${no} | ${basis} | ${question} | ☐ U ☐ UD ☐ UY ☐ S |  |  |`;
const document = (rows = [row("018-01"), row("018-02")], meta: Record<string, string> = {}) => {
  const all = { no: "CL-QM-018", ad_tr: "Deneme Listesi", rev: "00", yururluk: "02.11.2026", dil: "TR", ...meta };
  return ["---", ...Object.entries(all).map(([k, v]) => `${k}: "${v}"`), "---", "", "# Deneme Listesi", "", "## 1. Denetim Bilgileri", "", "| Alan | Bilgi |", "|---|---|", "| Yer |  |", "",
    "### A. Ortak", "", "<!-- tablo: 1,2,3 -->", "| No | Dayanak | Kontrol kalemi | Sonuç | Kanıt ve açıklama | NCR |", "|---|---|---|---|---|---|", rows[0], "",
    "### B. Özgü", "", "| No | Dayanak | Kontrol kalemi | Sonuç | Kanıt ve açıklama | NCR |", "|---|---|---|---|---|---|", ...rows.slice(1), "",
    "## 4. Ek Sorular", "", "| Soru no | Dayanak | Soru | Sonuç | Kanıt ve açıklama | NCR |", "|---|---|---|---|---|---|", "| EK-01 |  |  |  |  |  |"].join("\n");
};
const errorsOf = (source: string) => {
  const r = parseChecklistDocument(source);
  return r.ok ? [] : r.errors;
};

describe("parseChecklistDocument", () => {
  it("künyeyi, bölümleri ve maddeleri okur; öteki tabloları almaz", () => {
    expect(parseChecklistDocument(document())).toEqual({ ok: true, doc: {
      code: "CL-QM-018", revision: "00", title: "Deneme Listesi", effective_on: "2026-11-02",
      items: [{ section: "A. Ortak", basis: "Dayanak; sözleşme", question: "Kayıt var mı?" }, { section: "B. Özgü", basis: "Dayanak; sözleşme", question: "Kayıt var mı?" }],
    } });
  });
  it("Windows satır sonunu ve baştaki BOM işaretini kabul eder", () => {
    expect(parseChecklistDocument(`\uFEFF${document().replaceAll("\n", "\r\n")}`).ok).toBe(true);
  });
  it("atlanan, tekrarlanan veya başka listeye ait maddeyi reddeder", () => {
    expect(errorsOf(document([row("018-01"), row("018-03")]))).toEqual(['018-02 beklenirken "018-03" geldi']);
    expect(errorsOf(document([row("018-01"), row("018-01")]))).toHaveLength(1);
    expect(errorsOf(document([row("018-01"), row("019-02")]))).toHaveLength(1);
  });
  it("dayanağı veya sorusu boş maddeyi reddeder", () => {
    expect(errorsOf(document([row("018-01"), row("018-02", "")]))).toEqual(["018-02: dayanak veya kontrol kalemi boş"]);
    expect(errorsOf(document([row("018-01"), row("018-02", "Sözleşme", "")]))).toHaveLength(1);
  });
  it("eksik künyeyi, geçersiz tarihi ve İngilizce belgeyi reddeder", () => {
    expect(errorsOf(document(undefined, { rev: "1", yururluk: "31.02.2026", dil: "EN" }))).toHaveLength(3);
    expect(errorsOf("düz metin")).toHaveLength(5);
  });
});
