import { describe, it, expect, afterEach } from "vitest";
import { requireEnv } from "@/lib/env";

describe("requireEnv", () => {
  afterEach(() => { delete process.env.TEST_VAR; });

  it("değişken tanımlıysa değerini döner", () => {
    process.env.TEST_VAR = "abc";
    expect(requireEnv("TEST_VAR")).toBe("abc");
  });

  it("değişken yoksa adını içeren hata fırlatır", () => {
    expect(() => requireEnv("TEST_VAR")).toThrow("TEST_VAR");
  });
});
