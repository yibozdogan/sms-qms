import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { contentHash } from "@/lib/regulations/ai-check";
import { validateApplicabilityFile } from "@/lib/regulations/applicability";

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

type Row = { id: string; ref: string; body: string };

async function main() {
  const file = process.argv.slice(2).find((a) => !a.startsWith("--"));
  if (!file) fail("Kullanım: npm run record:applicability -- <dosya.applicability.json>");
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
  if (revision.status === "superseded") fail("Eski revizyona uygulanabilirlik önerisi yazılamaz");

  const requirements = await fetchAll<Row>((from, to) =>
    db
      .from("requirements")
      .select("id, ref, body")
      .eq("revision_id", revision.id)
      .order("sort_order")
      .order("id")
      .range(from, to),
  ).catch((e: Error) => fail(e.message));

  const parsed = validateApplicabilityFile(raw, requirements.map((r) => r.ref));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const suggestions = parsed.value;
  if (contentHash(requirements) !== suggestions.content_sha256) {
    fail("Öneri dosyası bu revizyonun metnine ait değil (content_sha256 uyuşmuyor): ajan farklı bir metne öneri yazmış. " +
      "Ajanı güncel metinle yeniden çalıştırın.");
  }

  // Öneri her zaman yazılır; kararlar (applicability) ayrı kalır ve bu betik onlara dokunamaz.
  const idByRef = new Map(requirements.map((r) => [r.ref, r.id]));
  for (const r of suggestions.results) {
    const { error } = await db
      .from("requirements")
      .update({
        applicability_suggestion: r.suggestion,
        applicability_suggestion_note: r.note,
        applicability_suggester: `${suggestions.suggester} · profil ${suggestions.profile_version}`,
      })
      .eq("id", idByRef.get(r.ref));
    if (error) fail(`${r.ref}: ${error.message}`);
  }

  const applicable = suggestions.results.filter((r) => r.suggestion === "applicable").length;
  console.log(`✓ ${suggestions.results.length} madde için öneri: ${applicable} uygulanır, ${suggestions.results.length - applicable} uygulanmaz`);

  const { data: stats, error: sErr } = await db
    .from("regulation_revision_stats")
    .select("applicability_suggested")
    .eq("revision_id", revision.id)
    .maybeSingle();
  if (sErr) fail(sErr.message);
  console.log(`  Onay bekleyen: ${Number(stats?.applicability_suggested ?? 0)}`);
}

main();
