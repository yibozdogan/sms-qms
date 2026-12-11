import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { planRequirements, removedRefs, validateRegulationFile, type PreviousRequirement } from "@/lib/regulations/file";

const BATCH = 100;

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

async function main() {
  const args = process.argv.slice(2);
  const replace = args.includes("--replace");
  const file = args.find((a) => !a.startsWith("--"));
  if (!file) fail("Kullanım: npm run import:regulation -- <dosya.json> [--replace]");

  const parsed = validateRegulationFile(JSON.parse(await readFile(file, "utf8")));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const data = parsed.value;
  const db = createServiceClient();

  // Otorite
  let { data: authority, error } = await db.from("authorities").select("id").eq("code", data.authority.code).maybeSingle();
  if (error) fail(error.message);
  if (!authority) {
    ({ data: authority, error } = await db.from("authorities").insert(data.authority).select("id").single());
    if (error || !authority) fail(error?.message ?? "otorite eklenemedi");
    console.log(`+ otorite ${data.authority.code}`);
  }

  // Mevzuat
  let { data: regulation, error: regError } = await db
    .from("regulations")
    .select("id, title")
    .eq("authority_id", authority.id)
    .eq("code", data.regulation.code)
    .maybeSingle();
  if (regError) fail(regError.message);
  if (!regulation) {
    ({ data: regulation, error: regError } = await db
      .from("regulations")
      .insert({ authority_id: authority.id, ...data.regulation })
      .select("id, title")
      .single());
    if (regError || !regulation) fail(regError?.message ?? "mevzuat eklenemedi");
    console.log(`+ mevzuat ${data.regulation.code}`);
  } else if (regulation.title !== data.regulation.title) {
    console.warn(`! mevzuat başlığı farklı (veritabanı: "${regulation.title}"); değiştirilmedi`);
  }

  // Revizyon
  const { data: existing, error: exError } = await db
    .from("regulation_revisions")
    .select("id, status")
    .eq("regulation_id", regulation.id)
    .eq("label", data.revision.label)
    .maybeSingle();
  if (exError) fail(exError.message);

  let revisionId: string;
  if (existing) {
    if (existing.status !== "draft") fail(`${data.regulation.code} ${data.revision.label} zaten ${existing.status}; değiştirilemez`);
    if (!replace) fail(`${data.regulation.code} ${data.revision.label} taslağı var. Yeniden yüklemek için --replace ekleyin.`);
    const { error: delError } = await db.from("requirements").delete().eq("revision_id", existing.id);
    if (delError) fail(delError.message);
    const { error: updError } = await db
      .from("regulation_revisions")
      .update({
        published_on: data.revision.published_on ?? null,
        effective_on: data.revision.effective_on,
        source_path: data.revision.source_path,
      })
      .eq("id", existing.id);
    if (updError) fail(updError.message);
    revisionId = existing.id;
    console.log(`~ taslak ${data.revision.label} yeniden yükleniyor`);
  } else {
    const { data: created, error: revError } = await db
      .from("regulation_revisions")
      .insert({ regulation_id: regulation.id, ...data.revision })
      .select("id")
      .single();
    if (revError || !created) fail(revError?.message ?? "revizyon eklenemedi");
    revisionId = created.id;
    console.log(`+ revizyon ${data.revision.label} (taslak)`);
  }

  // Önceki yürürlükteki revizyonun maddeleri
  let previous: PreviousRequirement[] = [];
  const { data: current, error: curError } = await db
    .from("regulation_revisions")
    .select("id, label")
    .eq("regulation_id", regulation.id)
    .eq("status", "current")
    .maybeSingle();
  if (curError) fail(curError.message);
  if (current) {
    previous = await fetchAll<PreviousRequirement>((from, to) =>
      db.from("requirements").select("id, ref, body").eq("revision_id", current.id).order("sort_order").order("id").range(from, to),
    ).catch((e: Error) => fail(e.message));
    console.log(`  karşılaştırma: yürürlükteki ${current.label} (${previous.length} madde)`);
  }

  const planned = planRequirements(previous, data.requirements);
  const ids = new Map(planned.map((r) => [r.ref, randomUUID()]));
  const rows = planned.map((r, i) => ({
    id: ids.get(r.ref),
    revision_id: revisionId,
    parent_id: r.parent_ref ? ids.get(r.parent_ref) : null,
    ref: r.ref,
    sort_order: i + 1,
    heading: r.heading ?? null,
    body: r.body,
    predecessor_id: r.predecessor_id,
    change: r.change,
  }));

  // Üst madde her zaman önce gelir (doğrulayıcı garanti eder); partiler sırayla eklenir.
  for (let i = 0; i < rows.length; i += BATCH) {
    const { error: insError } = await db.from("requirements").insert(rows.slice(i, i + BATCH));
    if (insError) fail(`madde eklenemedi (${i + 1}. satırdan itibaren): ${insError.message}`);
  }

  const count = (c: string) => planned.filter((r) => r.change === c).length;
  console.log(`✓ ${rows.length} madde yüklendi: ${count("new")} yeni, ${count("modified")} değişmiş, ${count("unchanged")} aynı`);
  const removed = removedRefs(previous, data.requirements);
  if (removed.length > 0) console.log(`  yeni revizyonda bulunmayan maddeler: ${removed.join(", ")}`);
  console.log("  Maddeler ajan kontrolü bekliyor. Doğrulama ajanının sonucunu npm run record:ai-check ile kaydedin.");
}

main();
