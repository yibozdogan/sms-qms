import { describe, expect, it } from "vitest";
import { formatDate } from "./format";

describe("formatDate", () => {
  it("düz tarihi gün.ay.yıl yazar, saat dilimine göre kaymaz", () => {
    expect(formatDate("2026-01-05")).toBe("05.01.2026");
  });
  it("boş değerde tire döner", () => {
    expect(formatDate(null)).toBe("-");
  });
});
