"use client";

import { Suspense } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";

const TABS = [
  { href: "/denetim", label: "İç denetim" },
  { href: "/saglayicilar", label: "Tedarikçi denetimi" },
  { href: "/denetim/formlar", label: "Kontrol formları ve denetçiler" },
];

function Tabs({ active }: { active?: string }) {
  return (
    <nav aria-label="Denetim" className="mb-6 flex flex-wrap gap-x-6 gap-y-1 border-b print:hidden">
      {TABS.map((t) => (
        <Link key={t.href} href={t.href} aria-current={t.href === active ? "page" : undefined}
          className="-mb-px border-b-2 border-transparent py-2 hover:underline aria-[current=page]:border-slate-900 aria-[current=page]:font-semibold">{t.label}</Link>
      ))}
    </nav>
  );
}

function ActiveTabs() {
  const path = usePathname();
  return <Tabs active={path.startsWith("/saglayicilar") ? "/saglayicilar" : path.startsWith("/denetim/formlar") ? "/denetim/formlar" : "/denetim"} />;
}

/** Denetim başlığının kolları; kontrol formları ikisinde ortaktır. Değişken adresli sayfada usePathname Suspense ister. */
export function AuditTabs() {
  return <Suspense fallback={<Tabs />}><ActiveTabs /></Suspense>;
}
