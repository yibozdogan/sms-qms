import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import {
  CELL_STATES, ITEM_STATES, cellLabel, countByState, documents, filterItems, paginate, parseFilters, placesOf,
  type Baseline, type TraceItem,
} from "./traceability";

const item = (over: Partial<TraceItem>): TraceItem => ({
  belge: "SHT-OPS", slug: "sht-ops", ref: "ORO.GEN.110", baslik: "İşletici sorumlulukları", oneri: "applicable",
  durum: "karsilaniyor", not: "", kapsama: {}, ...over,
});

describe("izlenebilirlik süzme", () => {
  const items = [
    item({ kapsama: { "OM-A": { durum: "yesil", yerler: [[0, "tam"]] } } }),
    item({ belge: "SHT-CAM", ref: "M.A.201", baslik: "Sorumluluklar", durum: "eksik", kapsama: { CAME: { durum: "kirmizi", yerler: [] } } }),
    item({ ref: "CAT.OP.MPA.311", baslik: "Varışta iniş mesafesi", durum: "konu_var" }),
  ];

  it("durum, kolon, belge ve metinle süzer", () => {
    const f = (o: Partial<ReturnType<typeof parseFilters>>) => filterItems(items, { durum: null, kolon: null, belge: null, q: "", ...o });
    expect(f({ durum: "eksik" }).map((i) => i.ref)).toEqual(["M.A.201"]);
    expect(f({ kolon: "OM-A" })).toHaveLength(3);
    expect(f({ kolon: "OM-A", durum: "karsilaniyor" }).map((i) => i.ref)).toEqual(["ORO.GEN.110"]);
    expect(f({ kolon: "OM-A", durum: "atif_yok" }).map((i) => i.ref)).toEqual(["M.A.201", "CAT.OP.MPA.311"]);
    expect(f({ kolon: "CAME", durum: "eksik" }).map((i) => i.ref)).toEqual(["M.A.201"]);
    expect(f({ belge: "SHT-OPS" })).toHaveLength(2);
    expect(f({ q: "İNİŞ" }).map((i) => i.ref)).toEqual(["CAT.OP.MPA.311"]);
  });

  it("geçersiz parametreleri yok sayar", () => {
    expect(parseFilters({ durum: "x", kolon: "OM-Z", belge: ["SHT-OPS", "y"], q: " ab " }, ["OM-A"], ["SHT-OPS"])).toEqual({
      durum: null, kolon: null, belge: "SHT-OPS", q: "ab",
    });
  });

  it("durum sayılarını ve belge listesini verir", () => {
    expect(countByState(items)).toMatchObject({ karsilaniyor: 1, eksik: 1, konu_var: 1, kismen: 0 });
    expect(countByState(items, "OM-A")).toMatchObject({ karsilaniyor: 1, atif_yok: 2 });
    expect(documents(items)).toEqual(["SHT-CAM", "SHT-OPS"]);
  });

  it("sayfalar ve sayfa numarasını sınırlar", () => {
    expect(paginate([1, 2, 3, 4, 5], 2, 2)).toEqual({ rows: [3, 4], page: 2, pages: 3 });
    expect(paginate([1, 2], 9, 2).page).toBe(1);
    expect(paginate([], 1, 2)).toEqual({ rows: [], page: 1, pages: 1 });
  });

  it("hücre etiketini kısaltır, prosedürlerde doküman adını ekler", () => {
    const p = (bolum: string, dokuman = "OM-A") => ({ dokuman, bolum, baslik: "", yer: "govde" as const, atif: "", metin: "", tur: "tam" });
    expect(cellLabel("OM-A", [p("08.01"), p("08.01"), p("08.02")])).toBe("08.01, 08.02");
    expect(cellLabel("Prosedürler", [p("5.2", "P-FO-001")])).toBe("P-FO-001 5.2");
    expect(cellLabel("OM-A", [p("")])).toBe("✓");
    expect(cellLabel("OM-A", [p("01.01.01"), p("02.02.02"), p("03.03.03"), p("04.04.04")], 20)).toBe("01.01.01, 02.02.02 …");
  });
});

describe("repodaki baseline dosyası", () => {
  const b = JSON.parse(readFileSync(path.join(__dirname, "../../../regulations/compliance/aeroglobe/izlenebilirlik.json"), "utf8")) as Baseline;

  it("geçerli durumlar ve yer indeksleri içerir", () => {
    expect(b.items.length).toBeGreaterThan(3000);
    for (const it of b.items) {
      expect(ITEM_STATES).toContain(it.durum);
      for (const [col, cov] of Object.entries(it.kapsama)) {
        expect(b.meta.kolonlar).toContain(col);
        expect(CELL_STATES).toContain(cov.durum);
        expect(placesOf(b, cov)).toHaveLength(cov.yerler.length);
      }
    }
  });

  it("kırmızı hücre sayısı gerçekten eksik 71 maddeyle tutar", () => {
    const red = b.items.flatMap((i) => Object.values(i.kapsama)).filter((c) => c.durum === "kirmizi");
    expect(red).toHaveLength(71);
  });
});
