import { describe, it, expect } from "vitest";
import { mfaGate } from "@/lib/auth/mfa-gate";

describe("mfaGate", () => {
  it("giriş sayfası herkese açık", () => {
    expect(mfaGate({ path: "/login", hasUser: false, currentLevel: null })).toBe("allow");
  });
  it("oturum yoksa girişe yönlendirir", () => {
    expect(mfaGate({ path: "/tasks", hasUser: false, currentLevel: null })).toBe("login");
  });
  it("aal1 oturum MFA sayfasına yönlendirilir", () => {
    expect(mfaGate({ path: "/tasks", hasUser: true, currentLevel: "aal1" })).toBe("mfa");
  });
  it("aal1 oturum MFA sayfasının kendisini görebilir", () => {
    expect(mfaGate({ path: "/mfa", hasUser: true, currentLevel: "aal1" })).toBe("allow");
  });
  it("aal2 oturum her sayfayı görebilir", () => {
    expect(mfaGate({ path: "/tasks", hasUser: true, currentLevel: "aal2" })).toBe("allow");
  });
});
