import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { fqm010Csv } from "@/lib/providers/f-qm-010";
import type { RegisterRow } from "@/lib/providers/labels";

// F-QM-010'u CSV verir; kişi yalnız görebildiği satırları alır (RLS).
export async function GET(request: NextRequest) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.redirect(new URL("/login", request.url));
  const { data: full } = await supabase.rpc("can_open_providers");
  if (full !== true) return new NextResponse("Bulunamadı.", { status: 404 });
  const { data, error } = await supabase.from("provider_register").select("*").order("name").returns<RegisterRow[]>();
  if (error) {
    console.error("F-QM-010 dışa aktarımı başarısız:", error.message);
    return new NextResponse("F-QM-010 dışa aktarılamadı.", { status: 500 });
  }
  return new NextResponse(fqm010Csv(data ?? []), {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="F-QM-010-${istanbulToday()}.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
