import { readFile } from "node:fs/promises";
import path from "node:path";
import type { Baseline } from "./traceability";

// Onaylanmış uyum baseline'ı repoda durur (regulations/compliance). next.config.ts dosyayı /uyum izine ekler.
export const BASELINE_PATH = path.join(process.cwd(), "regulations/compliance/aeroglobe/izlenebilirlik.json");

let cached: Promise<Baseline> | null = null;

export function loadBaseline(): Promise<Baseline> {
  cached ??= readFile(BASELINE_PATH, "utf8").then((t) => JSON.parse(t) as Baseline).catch((e) => {
    cached = null;
    throw e;
  });
  return cached;
}
