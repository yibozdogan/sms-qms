import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { PROVIDER_BUCKET } from "@/lib/providers/documents";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Belgeyi bir dakikalık bağlantıyla açar. Kaydı göremeyen kişi (RLS) belgeyi de bulamaz.
export async function GET(_request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const supabase = await createClient();
  const { data } = UUID.test(id)
    ? await supabase.from("provider_documents").select("storage_path, file_name").eq("id", id).maybeSingle()
    : { data: null };
  const link = data ? await supabase.storage.from(PROVIDER_BUCKET).createSignedUrl(data.storage_path, 60) : null;
  if (!link?.data) return new NextResponse("Belge bulunamadı.", { status: 404 });
  return NextResponse.redirect(link.data.signedUrl);
}
