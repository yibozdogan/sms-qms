import { readFile, writeFile } from "node:fs/promises";
import { contentHash } from "@/lib/regulations/ai-check";

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

async function main() {
  const [checkPath, regPath] = process.argv.slice(2).filter((a) => !a.startsWith("--"));
  if (!checkPath || !regPath) fail("Kullanım: npm run stamp:ai-check -- <dosya.ai-check.json> <mevzuat.json>");
  const check = JSON.parse(await readFile(checkPath, "utf8"));
  const reg = JSON.parse(await readFile(regPath, "utf8"));
  if (typeof check !== "object" || check === null || typeof reg !== "object" || reg === null) fail("Dosyalar JSON nesnesi olmalı");

  if (check.authority_code !== reg.authority?.code) fail(`Otorite kodu uyuşmuyor: ${check.authority_code} / ${reg.authority?.code}`);
  if (check.regulation_code !== reg.regulation?.code) fail(`Mevzuat kodu uyuşmuyor: ${check.regulation_code} / ${reg.regulation?.code}`);
  if (check.revision_label !== reg.revision?.label) fail(`Revizyon etiketi uyuşmuyor: ${check.revision_label} / ${reg.revision?.label}`);
  if (!Array.isArray(reg.requirements)) fail("Mevzuat dosyasında requirements listesi yok");
  if (!Array.isArray(check.results)) fail("Kontrol dosyasında results listesi yok");

  const regRefs = new Set<string>(reg.requirements.map((r: { ref: string }) => r.ref));
  const checkRefs = new Set<string>(check.results.map((r: { ref: string }) => r.ref));
  const onlyReg = [...regRefs].filter((r) => !checkRefs.has(r));
  const onlyCheck = [...checkRefs].filter((r) => !regRefs.has(r));
  if (onlyReg.length > 0 || onlyCheck.length > 0) {
    fail(`Madde listeleri farklı. Yalnız mevzuatta: ${onlyReg.join(", ") || "-"}; yalnız kontrolde: ${onlyCheck.join(", ") || "-"}`);
  }

  const hash = contentHash(reg.requirements);
  // Metin düzeyinde ekle/değiştir: dosyanın geri kalan biçimi (satır içi nesneler dahil) olduğu gibi kalır.
  const text = await readFile(checkPath, "utf8");
  const line = /^([ \t]*)"content_sha256":[ \t]*"[^"\n]*",?[ \t]*$/m;
  let out: string;
  if (line.test(text)) {
    out = text.replace(line, (_m, indent: string) => `${indent}"content_sha256": "${hash}",`);
  } else {
    const anchor = /^([ \t]*)"checker":[^\n]*,[ \t]*$/m;
    if (!anchor.test(text)) fail("Kontrol dosyasında \"checker\" satırı bulunamadı; biçim beklenenden farklı");
    out = text.replace(anchor, (m, indent: string) => `${m}\n${indent}"content_sha256": "${hash}",`);
  }
  if (JSON.parse(out).content_sha256 !== hash) fail("Damga yazılamadı; dosya biçimi beklenenden farklı");
  await writeFile(checkPath, out);
  console.log(`✓ ${checkPath}: content_sha256 = ${hash}`);
}

main();
