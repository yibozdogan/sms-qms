import { describe, expect, it } from "vitest";
import { evidencePath, formatBytes, safeFileName } from "./evidence";

describe("kanıt dosyası", () => {
  it("Türkçe ve özel karakterleri güvenli ada çevirir", () => {
    expect(safeFileName("EGGK tutanağı Şubat 2026.pdf")).toBe("EGGK-tutanagi-Subat-2026.pdf");
    expect(safeFileName("../../gizli")).toBe("gizli");
    expect(safeFileName("???")).toBe("dosya");
  });
  it("yolu denetim/satır/rastgele-ad biçiminde kurar", () => {
    expect(evidencePath("a", "b", "Foto 1.jpg", "r1")).toBe("a/b/r1-Foto-1.jpg");
  });
  it("boyutu okunur biçimde verir", () => {
    expect(formatBytes(512)).toBe("512 B");
    expect(formatBytes(2048)).toBe("2 KB");
    expect(formatBytes(3 * 1024 * 1024)).toBe("3.0 MB");
    expect(formatBytes(null)).toBe("");
  });
});
