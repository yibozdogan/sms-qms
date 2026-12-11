import { timingSafeEqual } from "node:crypto";
import { dispatchNotifications } from "@/lib/notifications/dispatch";
import { SupabaseNotificationRepo } from "@/lib/notifications/supabase-repo";
import { ResendSender } from "@/lib/notifications/resend-sender";
import { createServiceClient } from "@/lib/supabase/service";
import { requireEnv } from "@/lib/env";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  const given = Buffer.from(request.headers.get("authorization") ?? "");
  const expected = Buffer.from(`Bearer ${requireEnv("CRON_SECRET")}`);
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) {
    return new Response("unauthorized", { status: 401 });
  }
  const result = await dispatchNotifications(
    new SupabaseNotificationRepo(createServiceClient()),
    new ResendSender(requireEnv("RESEND_API_KEY"), requireEnv("MAIL_FROM")),
    { appUrl: requireEnv("APP_URL") },
  );
  return Response.json(result);
}
