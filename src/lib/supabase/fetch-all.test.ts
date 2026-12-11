import { describe, expect, it } from "vitest";
import { fetchAll } from "./fetch-all";

function fake(total: number, calls: Array<[number, number]> = []) {
  const rows = Array.from({ length: total }, (_, i) => i);
  return async (from: number, to: number) => {
    calls.push([from, to]);
    return { data: rows.slice(from, to + 1), error: null };
  };
}

describe("fetchAll", () => {
  it("birden çok sayfayı birleştirir", async () => {
    const calls: Array<[number, number]> = [];
    const out = await fetchAll<number>(fake(2500, calls));
    expect(out).toHaveLength(2500);
    expect(out[2499]).toBe(2499);
    expect(calls).toEqual([[0, 999], [1000, 1999], [2000, 2999]]);
  });

  it("tek kısa sayfada durur", async () => {
    const calls: Array<[number, number]> = [];
    expect(await fetchAll<number>(fake(10, calls))).toHaveLength(10);
    expect(calls).toHaveLength(1);
  });

  it("sayfa boyutunun tam katında boş sayfayla biter", async () => {
    const calls: Array<[number, number]> = [];
    const out = await fetchAll<number>(fake(2000, calls), 1000);
    expect(out).toHaveLength(2000);
    expect(calls).toHaveLength(3);
  });

  it("boş sonuç döner", async () => {
    expect(await fetchAll<number>(fake(0))).toEqual([]);
  });

  it("data null ise boş sayar", async () => {
    expect(await fetchAll<number>(async () => ({ data: null, error: null }))).toEqual([]);
  });

  it("hatayı fırlatır", async () => {
    const page = async (from: number) =>
      from === 0 ? { data: [1, 2], error: null } : { data: null, error: { message: "boom" } };
    await expect(fetchAll<number>(page, 2)).rejects.toThrow("boom");
  });
});
