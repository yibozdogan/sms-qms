import { describe, expect, it } from "vitest";
import { withDepth } from "./tree";

describe("withDepth", () => {
  it("üst madde zincirine göre girinti derinliği hesaplar", () => {
    const items = [
      { id: "a", parent_id: null },
      { id: "b", parent_id: "a" },
      { id: "c", parent_id: "b" },
      { id: "d", parent_id: null },
    ];
    expect(withDepth(items).map((i) => [i.id, i.depth])).toEqual([["a", 0], ["b", 1], ["c", 2], ["d", 0]]);
  });
  it("listede olmayan üst maddeyi (filtrelenmiş görünüm) kök sayar", () => {
    expect(withDepth([{ id: "b", parent_id: "a" }]).map((i) => i.depth)).toEqual([0]);
  });
  it("üst madde döngüsünde sonsuz döngüye girmez", () => {
    const cyc = [
      { id: "a", parent_id: "b" },
      { id: "b", parent_id: "a" },
      { id: "s", parent_id: "s" },
    ];
    const out = withDepth(cyc);
    expect(out).toHaveLength(3);
    for (const i of out) expect(Number.isFinite(i.depth)).toBe(true);
    expect(out.every((i) => i.depth <= cyc.length)).toBe(true);
  });
});
