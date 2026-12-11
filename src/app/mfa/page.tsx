"use client";
import { useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/browser";

export default function MfaPage() {
  const [factorId, setFactorId] = useState<string | null>(null);
  const [qr, setQr] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const supabase = createClient();
    (async () => {
      const { data } = await supabase.auth.mfa.listFactors();
      const verified = data?.totp.find((f) => f.status === "verified");
      if (verified) {
        setFactorId(verified.id);
        return;
      }
      const { data: enrolled, error } = await supabase.auth.mfa.enroll({ factorType: "totp" });
      if (error) {
        setError(error.message);
        return;
      }
      setFactorId(enrolled.id);
      setQr(enrolled.totp.qr_code);
    })();
  }, []);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!factorId) return;
    const { error } = await createClient().auth.mfa.challengeAndVerify({ factorId, code });
    if (error) setError("Kod hatalı veya süresi doldu.");
    else window.location.href = "/tasks";
  }

  return (
    <main className="mx-auto mt-24 max-w-sm p-6">
      <h1 className="mb-4 text-2xl font-semibold">İki adımlı doğrulama</h1>
      {qr && (
        <div className="mb-4">
          <p className="mb-2 text-sm">Doğrulayıcı uygulamanızla (Google Authenticator, Microsoft Authenticator vb.) bu kodu okutun:</p>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={qr} alt="MFA QR kodu" className="h-48 w-48" />
        </div>
      )}
      <form onSubmit={onSubmit} className="space-y-4">
        <input className="w-full rounded border p-2 tracking-widest" inputMode="numeric" maxLength={6} placeholder="6 haneli kod" value={code} onChange={(e) => setCode(e.target.value)} required />
        {error && <p className="text-sm text-red-600">{error}</p>}
        <button className="w-full rounded bg-slate-900 p-2 text-white" type="submit">Doğrula</button>
      </form>
    </main>
  );
}
