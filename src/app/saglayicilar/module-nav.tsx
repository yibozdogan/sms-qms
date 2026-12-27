"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

const ITEMS = [
  { href: "/saglayicilar", label: "Genel bakış", all: false },
  { href: "/saglayicilar/onayli", label: "Onaylı liste", all: true },
  { href: "/saglayicilar/takvim", label: "Denetim takvimi", all: false },
  { href: "/saglayicilar/denetimler", label: "Denetimler", all: false },
  { href: "/saglayicilar/bulgular", label: "Bulgular", all: false },
  { href: "/saglayicilar/belgeler", label: "Belgeler", all: false },
  { href: "/saglayicilar/firmalar", label: "Firmalar", all: false },
  { href: "/saglayicilar/ayarlar", label: "Sahalar ve tatiller", all: false },
];

export function ModuleNav({ full }: { full: boolean }) {
  const path = usePathname();
  return (
    <nav aria-label="Tedarikçi denetimi" className="flex gap-1 overflow-x-auto text-sm md:w-44 md:shrink-0 md:flex-col print:hidden">
      {ITEMS.filter((i) => full || i.all).map((i) => {
        const active = i.href === "/saglayicilar" ? path === i.href : path.startsWith(i.href);
        return (
          <Link key={i.href} href={i.href} aria-current={active ? "page" : undefined}
            className={`whitespace-nowrap rounded px-3 py-2 ${active ? "bg-slate-900 text-white" : "hover:bg-slate-100"}`}>{i.label}</Link>
        );
      })}
    </nav>
  );
}
