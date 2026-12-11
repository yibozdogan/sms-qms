import { describe, expect, it } from "vitest";
import { userMessage } from "./db-error";

const FALLBACK = "İşlem kaydedilemedi.";

describe("userMessage", () => {
  it("veritabanı iş kuralı mesajını gösterir", () => {
    expect(userMessage({ code: "23514", message: "Doğrulanmamış 3 madde var; revizyon yürürlüğe alınamaz" }, FALLBACK))
      .toBe("Doğrulanmamış 3 madde var; revizyon yürürlüğe alınamaz");
    expect(userMessage({ code: "P0001", message: "Gözden geçirme işini üstlenecek aktif uyum yöneticisi veya sorumlu müdür yok" }, FALLBACK))
      .toBe("Gözden geçirme işini üstlenecek aktif uyum yöneticisi veya sorumlu müdür yok");
  });
  it("Postgres'in İngilizce sistem mesajlarını gizler", () => {
    expect(userMessage({ code: "42501", message: "new row violates row-level security policy for table \"requirements\"" }, FALLBACK)).toBe(FALLBACK);
    expect(userMessage({ code: "42501", message: "permission denied for table requirements" }, FALLBACK)).toBe(FALLBACK);
    expect(userMessage({ code: "23514", message: "new row for relation \"requirements\" violates check constraint" }, FALLBACK)).toBe(FALLBACK);
  });
  it("bilinmeyen kod ve boş hata için yedek metni döner", () => {
    expect(userMessage({ code: "08006", message: "connection failure" }, FALLBACK)).toBe(FALLBACK);
    expect(userMessage(null, FALLBACK)).toBe(FALLBACK);
  });
});
