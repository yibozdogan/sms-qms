import { dispatchNotifications } from "@/lib/notifications/dispatch";
import { SupabaseNotificationRepo } from "@/lib/notifications/supabase-repo";
import { ResendSender } from "@/lib/notifications/resend-sender";
import { createServiceClient } from "@/lib/supabase/service";
import { requireEnv } from "@/lib/env";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  if (request.headers.get("authorization") !== `Bearer ${requireEnv("CRON_SECRET")}`) {
    return new Response("unauthorized", { status: 401 });
  }
  const result = await dispatchNotifications(
    new SupabaseNotificationRepo(createServiceClient()),
    new ResendSender(requireEnv("RESEND_API_KEY"), requireEnv("MAIL_FROM")),
  );
  return Response.json(result);
}
