# UAT: Plan 1 Çekirdek Altyapı

**Uygulayan:** ______  **Tarih:** ______  **Sürüm (git commit):** ______

| # | Senaryo | Beklenen | Sonuç (Geçti/Kaldı) | Not | Kanıt / ekran görüntüsü |
|---|---|---|---|---|---|
| 1 | Oturum açmadan /tasks adresine git | /login'e yönlendirilir | | | |
| 2 | Doğru şifreyle giriş yap | /mfa açılır, ilk girişte QR görünür | | | |
| 3 | Yanlış MFA kodu gir | "Kod hatalı" mesajı, /tasks açılmaz | | | |
| 4 | Doğru MFA kodu gir | /tasks açılır | | | |
| 5 | SQL Editor'da kendinize vadesi dün, bugün, 7 gün sonra ve 30 gün sonra olan 4 iş ekle | Kartlar 1/1/1/1, tabloda 4 satır ve doğru etiketler | | | |
| 6 | Bir işi `done` yap | Listeden düşer, sayaç azalır; `completed_at` dolu | | | |
| 7 | SQL Editor'da `update audit_log set action='X'` çalıştır | "audit_log is append-only" hatası | | | |
| 8 | `select scan_due_items()` iki kez çalıştır | İlki >0, ikincisi 0 döner | | | |
| 9 | Kendinize yönetici atayıp gecikmiş iş bırak, taramayı çalıştır | Yönetici için `escalation` bildirimi oluşur | | | |
| 10 | /api/cron/send-notifications uç noktasını doğru CRON_SECRET ile çağır | Bildirim e-postası gelir, `sent_at` dolar | | | |

**Onay:** Tüm senaryolar geçti / Açık kalan maddeler: ______
**İmza:** ______
