import { readdir, readFile, stat } from "node:fs/promises";
import path from "node:path";
import { validateRegulationFile } from "@/lib/regulations/file";

async function collect(target: string): Promise<string[]> {
  const info = await stat(target);
  if (info.isFile()) return target.endsWith(".json") && !target.endsWith(".ai-check.json") && !target.endsWith(".second-check.json") && !target.endsWith(".applicability.json") ? [target] : [];
  const entries = await readdir(target, { withFileTypes: true });
  const nested = await Promise.all(entries.map((e) => collect(path.join(target, e.name))));
  return nested.flat();
}

async function main() {
  const targets = process.argv.slice(2);
  if (targets.length === 0) {
    console.error("Kullanım: npm run validate:regulations -- <klasör veya dosya> [...]");
    process.exit(2);
  }
  const files = (await Promise.all(targets.map(collect))).flat().sort();
  let failed = 0;
  for (const file of files) {
    let raw: unknown;
    try {
      raw = JSON.parse(await readFile(file, "utf8"));
    } catch (e) {
      failed++;
      console.error(`✗ ${file}: JSON okunamadı (${(e as Error).message})`);
      continue;
    }
    const result = validateRegulationFile(raw);
    if (result.ok) {
      console.log(`✓ ${file}: ${result.value.regulation.code} ${result.value.revision.label}, ${result.value.requirements.length} madde`);
    } else {
      failed++;
      console.error(`✗ ${file}`);
      for (const err of result.errors) console.error(`    - ${err}`);
    }
  }
  console.log(`${files.length} dosya, ${failed} hatalı`);
  process.exit(failed > 0 ? 1 : 0);
}

main();
