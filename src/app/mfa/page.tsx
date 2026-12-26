"use client";
import { useEffect, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/browser";

const START_ERROR = "İki adımlı doğrulama başlatılamadı. Lütfen tekrar deneyin.";

export default function MfaPage() {
  const [factorId, setFactorId] = useState<string | null>(null);
  const [qr, setQr] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const started = useRef(false);

  useEffect(() => {
    if (started.current) return;
    started.current = true;
    const supabase = createClient();
    (async () => {
      try {
        const { data, error: listError } = await supabase.auth.mfa.listFactors();
        if (listError || !data) {
          setError(START_ERROR);
          return;
        }
        const verified = data.totp.find((f) => f.status === "verified");
        if (verified) {
          setFactorId(verified.id);
          return;
        }
        const stale = (data.all ?? []).filter((f) => f.factor_type === "totp" && f.status === "unverified");
        for (const f of stale) {
          await supabase.auth.mfa.unenroll({ factorId: f.id });
        }
        const { data: enrolled, error: enrollError } = await supabase.auth.mfa.enroll({ factorType: "totp" });
        if (enrollError || !enrolled) {
          setError(START_ERROR);
          return;
        }
        setFactorId(enrolled.id);
        setQr(enrolled.totp.qr_code);
      } catch {
        setError(START_ERROR);
      }
    })();
  }, []);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!factorId) return;
    setSubmitting(true);
    setError(null);
    try {
      const { error } = await createClient().auth.mfa.challengeAndVerify({ factorId, code });
      if (error) {
        setError("Kod hatalı veya süresi doldu.");
        setSubmitting(false);
      } else {
        window.location.href = "/tasks";
      }
    } catch {
      setError("Bağlantı hatası. Lütfen tekrar deneyin.");
      setSubmitting(false);
    }
  }

  async function onSignOut() {
    try {
      await createClient().auth.signOut();
    } catch {
      // oturum kapatılamasa da girişe dön
    }
    window.location.href = "/login";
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
        <div>
          <label htmlFor="mfa-code" className="mb-1 block text-sm font-medium">Doğrulama kodu</label>
          <input id="mfa-code" className="w-full min-h-11 rounded border p-2 text-base tracking-widest" inputMode="numeric" autoComplete="one-time-code" maxLength={6} placeholder="6 haneli kod" value={code} onChange={(e) => setCode(e.target.value)} required />
        </div>
        {error && <p role="alert" className="text-sm text-red-600">{error}</p>}
        <button className="w-full min-h-11 rounded bg-slate-900 p-2 text-base text-white disabled:opacity-50" type="submit" disabled={submitting}>Doğrula</button>
      </form>
      <button type="button" onClick={onSignOut} className="mt-4 w-full min-h-11 rounded border p-2 text-base">Çıkış yap</button>
    </main>
  );
}
