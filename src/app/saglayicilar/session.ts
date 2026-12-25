import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";

/** Oturumu açar. full: kişi kayıtları görebilir mi (yönetici veya sağlayıcı sahası direktörü). */
export async function providerSession() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const [{ data: full }, { data: director }, { data: manager }] = await Promise.all([
    supabase.rpc("can_open_providers"),
    supabase.rpc("has_role", { r: "compliance_manager" }),
    supabase.rpc("has_role", { r: "accountable_manager" }),
  ]);
  return { supabase, userId: user.id, full: full === true, isDirector: director === true, isAccountable: manager === true };
}

export async function requireFull() {
  const session = await providerSession();
  if (!session.full) notFound();
  return session;
}
