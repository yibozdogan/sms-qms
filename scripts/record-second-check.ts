import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { contentHash, validateSecondCheckFile } from "@/lib/regulations/ai-check";

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

type Row = { id: string; ref: string; body: string; ai_check: string; needs_human_review: boolean };

async function main() {
  const file = process.argv.slice(2).find((a) => !a.startsWith("--"));
  if (!file) fail("Kullanım: npm run record:second-check -- <dosya.second-check.json>");
  const raw: unknown = JSON.parse(await readFile(file, "utf8"));
  if (typeof raw !== "object" || raw === null) fail("Dosya bir JSON nesnesi olmalı");
  const head = raw as Record<string, unknown>;
  const db = createServiceClient();

  const { data: authority, error: aErr } = await db.from("authorities").select("id").eq("code", String(head.authority_code)).maybeSingle();
  if (aErr) fail(aErr.message);
  if (!authority) fail(`Otorite bulunamadı: ${String(head.authority_code)}`);
  const { data: regulation, error: rErr } = await db
    .from("regulations")
    .select("id")
    .eq("authority_id", authority.id)
    .eq("code", String(head.regulation_code))
    .maybeSingle();
  if (rErr) fail(rErr.message);
  if (!regulation) fail(`Mevzuat bulunamadı: ${String(head.regulation_code)}`);
  const { data: revision, error: vErr } = await db
    .from("regulation_revisions")
    .select("id, status")
    .eq("regulation_id", regulation.id)
    .eq("label", String(head.revision_label))
    .maybeSingle();
  if (vErr) fail(vErr.message);
  if (!revision) fail(`Revizyon bulunamadı: ${String(head.revision_label)}`);
  if (revision.status !== "draft") fail("İkinci ajan kontrolü yalnızca taslak revizyona yazılabilir");

  const requirements = await fetchAll<Row>((from, to) =>
    db
      .from("requirements")
      .select("id, ref, body, ai_check, needs_human_review")
      .eq("revision_id", revision.id)
      .order("sort_order")
      .order("id")
      .range(from, to),
  ).catch((e: Error) => fail(e.message));

  const parsed = validateSecondCheckFile(raw, requirements.map((r) => r.ref));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const check = parsed.value;
  if (contentHash(requirements) !== check.content_sha256) {
    fail("Kontrol dosyası bu revizyonun metnine ait değil (content_sha256 uyuşmuyor): ikinci ajan farklı bir metni kontrol etmiş. " +
      "İkinci ajanı güncel metinle yeniden çalıştırın.");
  }

  // Sonuçlar tam olarak örneklem satırlarını kapsamalı: insan incelemesi gereken ve ilk ajanın uyumlu bulduğu maddeler.
  const sample = requirements.filter((r) => r.needs_human_review && r.ai_check === "match").map((r) => r.ref);
  const given = new Set(check.results.map((r) => r.ref));
  const missing = sample.filter((ref) => !given.has(ref));
  const sampleSet = new Set(sample);
  const extra = check.results.map((r) => r.ref).filter((ref) => !sampleSet.has(ref));
  if (missing.length > 0 || extra.length > 0) {
    fail(
      "Sonuçlar örneklemle eşleşmiyor." +
        (missing.length > 0 ? `\n  Eksik maddeler: ${missing.join(", ")}` : "") +
        (extra.length > 0 ? `\n  Fazla maddeler (örneklemde değil): ${extra.join(", ")}` : ""),
    );
  }

  const idByRef = new Map(requirements.map((r) => [r.ref, r.id]));
  for (const r of check.results) {
    const { error } = await db
      .from("requirements")
      .update({ second_check: r.result, second_check_note: r.note ?? null, second_checker: check.checker })
      .eq("id", idByRef.get(r.ref));
    if (error) fail(`${r.ref}: ${error.message}`);
  }

  const matched = check.results.filter((r) => r.result === "match").length;
  console.log(`✓ ${check.results.length} örneklem maddesi: ${matched} uyumlu, ${check.results.length - matched} uyumsuz`);

  const { data: stats, error: sErr } = await db
    .from("regulation_revision_stats")
    .select("review_open")
    .eq("revision_id", revision.id)
    .maybeSingle();
  if (sErr) fail(sErr.message);
  const open = Number(stats?.review_open ?? 0);
  if (open > 0) console.log(`  İnsan incelemesi gereken: ${open} madde. Mevzuat ekranında "İnceleme bekliyor" filtresiyle açın.`);
}

main();
