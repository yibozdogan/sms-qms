import { redirect } from "next/navigation";

// Genel bakış Paket 5'te gelene kadar modül onaylı listeyle açılır.
export default function ProvidersPage() {
  redirect("/saglayicilar/onayli");
}
