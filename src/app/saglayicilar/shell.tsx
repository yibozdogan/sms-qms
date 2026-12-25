import { Suspense, type ReactNode } from "react";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { AuditTabs } from "@/components/audit-tabs";
import { ModuleNav } from "./module-nav";

async function Menu() {
  await io();
  const supabase = await createClient();
  const { data } = await supabase.rpc("can_open_providers");
  return <ModuleNav full={data === true} />;
}

/** Modülün ortak çerçevesi: SMS-QMS menüsü, Denetim sekmeleri, modül menüsü ve içerik. */
export function ProviderShell({ title, children }: { title: string; children: ReactNode }) {
  return (
    <main className="mx-auto w-full max-w-6xl p-6">
      <AppNav />
      <AuditTabs />
      <div className="flex flex-col gap-6 md:flex-row">
        <Suspense fallback={<div className="md:w-44" />}><Menu /></Suspense>
        <div className="min-w-0 flex-1">
          <h1 className="mb-6 text-2xl font-semibold">{title}</h1>
          <Suspense fallback={<p className="text-slate-600">Yükleniyor…</p>}>{children}</Suspense>
        </div>
      </div>
    </main>
  );
}
