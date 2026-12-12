import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { contentHash, selectSample, validateAiCheckFile } from "@/lib/regulations/ai-check";

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

async function main() {
  const file = process.argv.slice(2).find((a) => !a.startsWith("--"));
  if (!file) fail("Kullanım: npm run record:ai-check -- <dosya.ai-check.json>");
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
  // Yürürlükteki revizyona yalnız metin düzeltmesinden sonra (yeniden kontrol açıkken) yazılabilir.
  let rechecking = false;
  if (revision.status === "current") {
    const { count, error: cErr } = await db
      .from("requirement_text_corrections")
      .select("id", { count: "exact", head: true })
      .eq("revision_id", revision.id)
      .is("recheck_closed_at", null);
    if (cErr) fail(cErr.message);
    rechecking = (count ?? 0) > 0;
  }
  if (revision.status !== "draft" && !rechecking) {
    fail("Ajan kontrolü yalnızca taslak revizyona ya da metin düzeltmesinden sonra yeniden kontrol bekleyen yürürlükteki revizyona yazılabilir");
  }

  const requirements = await fetchAll<{ id: string; ref: string; body: string }>((from, to) =>
    db.from("requirements").select("id, ref, body").eq("revision_id", revision.id).order("sort_order").order("id").range(from, to),
  ).catch((e: Error) => fail(e.message));

  const parsed = validateAiCheckFile(raw, requirements.map((r) => r.ref));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const check = parsed.value;
  if (contentHash(requirements) !== check.content_sha256) {
    fail("Kontrol dosyası bu revizyonun metnine ait değil (content_sha256 uyuşmuyor): dosya farklı bir metni kontrol etmiş. " +
      "Doğrulama ajanını güncel metinle yeniden çalıştırın, sonra npm run stamp:ai-check ile damgalayın.");
  }
  if (check.missing_refs.length > 0) {
    fail(`Ajan kaynakta olup dosyada olmayan maddeler buldu: ${check.missing_refs.join(", ")}. ` +
      "Ayrıştırmayı düzeltip --replace ile yeniden içe aktarın, sonra kontrolü tekrarlayın.");
  }

  const idByRef = new Map(requirements.map((r) => [r.ref, r.id]));
  const matches = check.results.filter((r) => r.result === "match").map((r) => r.ref);
  const sample = new Set(selectSample(matches, check.content_sha256));

  for (const r of check.results) {
    const { error } = await db
      .from("requirements")
      .update({
        ai_check: r.result,
        ai_check_note: r.note ?? null,
        ai_checker: check.checker,
        needs_human_review: r.result === "mismatch" || sample.has(r.ref),
      })
      .eq("id", idByRef.get(r.ref));
    if (error) fail(`${r.ref}: ${error.message}`);
  }

  const mismatches = check.results.length - matches.length;
  console.log(`✓ ${check.results.length} madde: ${matches.length} uyumlu, ${mismatches} uyumsuz; örneklem ${sample.size}`);
  console.log(`  İnsan incelemesi gereken: ${mismatches + sample.size} madde. Mevzuat ekranında "İnceleme bekliyor" filtresiyle açın.`);
  if (rechecking) {
    const { data: closed, error: clErr } = await db.rpc("close_correction_recheck", { p_revision_id: revision.id });
    if (clErr) fail(clErr.message);
    console.log(closed
      ? "  Metin düzeltmesinin yeniden kontrolü tamamlandı; yürürlükteki revizyonun doğrulaması yeniden kilitlendi."
      : "  Metin düzeltmesinin yeniden kontrolü sürüyor (ajan kontrolü ya da inceleme bekleyen madde var).");
  }
}

main();
