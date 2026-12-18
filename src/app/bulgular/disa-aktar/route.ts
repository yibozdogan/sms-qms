import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { parseFindingFilters } from "@/lib/findings/labels";
import { findingsQuery } from "@/lib/findings/query";
import { findingsCsv } from "@/lib/findings/csv";

// Bulgu listesini ekrandaki süzgeçlerle CSV olarak verir; kullanıcının kendi oturumu ve RLS'i geçerlidir.
export async function GET(request: NextRequest) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return NextResponse.redirect(new URL("/login", request.url));

  const f = parseFindingFilters(Object.fromEntries(request.nextUrl.searchParams));
  const { data, error } = await findingsQuery(supabase, f);
  if (error) {
    console.error("bulgu dışa aktarımı başarısız:", error.message);
    return new NextResponse("Bulgular dışa aktarılamadı.", { status: 500 });
  }
  const rows = f.vade ? (data ?? []).filter((r) => r.due_status === f.vade) : (data ?? []);
  const stamp = new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date());
  return new NextResponse(findingsCsv(rows), {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="bulgular-${stamp}.csv"`,
      "Cache-Control": "no-store",
    },
  });
}
