import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  // Ana sayfa Görevlerim'e gider; sayfa içi redirect() dev ortamında "instant" doğrulama uyarısı üretiyordu.
  async redirects() {
    return [{ source: "/", destination: "/tasks", permanent: false }];
  },
  // Uyum matrisi repodaki baseline JSON'unu çalışma anında okur; sunucu izine eklenmeli.
  outputFileTracingIncludes: { "/uyum": ["./regulations/compliance/aeroglobe/izlenebilirlik.json"] },
  cacheComponents: true,
  partialPrefetching: true,
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
