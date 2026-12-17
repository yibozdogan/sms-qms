# UAT: Compliance Monitoring PR 1 — Bulgu ve CAP

Ön koşul: iki aktif kullanıcı (A: uyum yöneticisi, B: saha sorumlusu, ör. post holder), ikisi de iki adımlı doğrulamalı. Sorumlu müdür (C) ek süre senaryosu için.

| # | Adım | Beklenen |
|---|---|---|
| 1 | A: Bulgular > Denetim sahaları > "OPS / Uçuş operasyonu", sorumlu B | Saha listede görünür |
| 2 | A: Yeni bulgu, Seviye 1, vade boş | Vade = bugün + 10 gün; numara BLG-YYYY-001; B'nin Görevlerim'inde CAP işi |
| 3 | A: Seviye 1, vade bugün + 11 | "Vade, seviyenin azami süresini (10 gün) aşamaz" |
| 4 | B: Görevlerim'de bulgu işini tamamlamayı dene (API ile) | Reddedilir; iş yalnız bulgu kapanınca kapanır |
| 5 | B: CAP alanlarından birini boş bırakıp "Kaydet ve onaya sun" | Taslak kaydedilir, sunulamaz uyarısı |
| 6 | B: Tüm alanlar, hedef tarih vadeden sonra | "Hedef tarih bulgunun vadesini aşamaz" |
| 7 | B: Geçerli CAP'i sunar | Durum "CAP onay bekliyor"; CAP artık düzenlenemez |
| 8 | A: Gerekçesiz reddet | "Ret için gerekçe yazın" |
| 9 | A: Gerekçeyle reddet, B düzeltip yeniden sunar, A onaylar | Durum "CAP uygulanıyor" |
| 10 | B: "Uygulandı olarak bildir" (açıklamalı) | Durum "Etkinlik doğrulaması bekliyor" |
| 11 | A: "Etkin, bulguyu kapat" | Durum "Kapandı"; B'nin CAP işi tamamlandı; bulgu artık değiştirilemez |
| 12 | A: Aynı saha ve aynı mevzuat maddesiyle yeni bulgu | Listede "Tekrar: BLG-…-001" etiketi, ayrıntıda bağlantı |
| 13 | B: Seviye 2 bulguda ek süre ister, A (talep eden değil) veya C onaylar | Vade ve CAP işi uzar, "(uzatıldı)" ve ilk vade görünür |
| 14 | A: Kendi açtığı ek süre talebine karar vermeyi dener | Karar düğmeleri görünmez / veritabanı reddeder |
| 15 | Ek süre, karar gününden itibaren seviye süresini aşıyor | "Yeni vade seviyenin azami süresini aşamaz" |
| 16 | A: Gözlem (vadesiz) aç, CAP olmadan gerekçeyle kapat | Kapanır; vade işi açılmamıştır |
| 17 | Pano kartları ile "Gecikmiş" vb. süzgeç | Kart sayısı süzülmüş liste satır sayısına eşit |

Sonuç: ______  Uygulayan: ______  Tarih: ______  İmza: ______
