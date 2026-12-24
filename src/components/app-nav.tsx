import Link from "next/link";
import { signOut } from "@/app/auth-actions";

export function AppNav() {
  return (
    <nav className="mb-6 flex flex-wrap items-center gap-x-4 gap-y-2 border-b pb-3 text-sm">
      <Link href="/tasks" className="hover:underline">Görevlerim</Link>
      <Link href="/mevzuat" className="hover:underline">Mevzuat</Link>
      <Link href="/uyum" className="hover:underline">Uyum matrisi</Link>
      <Link href="/denetim" className="hover:underline">Denetim</Link>
      <Link href="/bulgular" className="hover:underline">Bulgular</Link>
      <Link href="/saglayicilar" className="hover:underline">Hizmet sağlayıcılar</Link>
      <form action={signOut} className="ml-auto">
        <button type="submit" className="text-slate-600 hover:underline">Çıkış</button>
      </form>
    </nav>
  );
}
