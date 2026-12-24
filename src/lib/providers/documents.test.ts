import { describe, expect, it } from "vitest";
import { documentFrom, providerDocumentPath } from "./documents";

describe("sağlayıcı belgeleri", () => {
  it("yolu sağlayıcıyla başlatır, adı sadeleştirir", () => {
    expect(providerDocumentPath("p1", "Onay belgesi ş.pdf", "ab12")).toBe("p1/ab12-Onay-belgesi-s.pdf");
  });
  it("yüklenmiş dosya yoksa null verir", () => {
    const f = new FormData();
    expect(documentFrom(f, "belge")).toBeNull();
    f.set("belge_path", "p1/x.pdf");
    f.set("belge_name", "x.pdf");
    expect(documentFrom(f, "belge")).toEqual({ path: "p1/x.pdf", name: "x.pdf", revision: "", document_date: "", valid_until: "" });
  });
});
