import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";

// Direktör'ün yüklediği boş F-QM-012; oturumu olan herkes bir dakikalık bağlantıyla indirir (depo kuralı).
export async function GET() {
  const supabase = await createClient();
  const { data: files } = await supabase.storage.from("provider-forms").list("", { limit: 1, search: "F-QM-012" });
  const type = files?.[0]?.metadata?.mimetype === "application/pdf" ? "pdf" : "docx";
  const { data } = await supabase.storage.from("provider-forms").createSignedUrl("F-QM-012", 60, { download: `F-QM-012.${type}` });
  if (!data) return new NextResponse("Boş F-QM-012 henüz yüklenmemiş. Sahalar ve tatiller ekranından yüklenir.", { status: 404, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  return NextResponse.redirect(data.signedUrl);
}
