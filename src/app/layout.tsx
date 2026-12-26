import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "SMS-QMS",
  description: "Emniyet ve uyumluluk yönetim sistemi",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="tr" className="h-full antialiased">
      <body className="min-h-full flex flex-col">{children}</body>
    </html>
  );
}
