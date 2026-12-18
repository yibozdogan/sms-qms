# UAT: Compliance Monitoring PR 2 — Program, denetim ve kontrol formu

Ön koşul: A uyum yöneticisi, C sorumlu müdür, D denetçi (yönetici olmayan personel), B OPS sahasının idari sorumlusu. Hepsi iki adımlı doğrulamalı. OPS sahası tanımlı.

| # | Adım | Beklenen |
|---|---|---|
| 1 | A: Denetim > Kontrol formları ve denetçiler: D'ye OPS yetkisi ver | D, OPS satırında görünür |
| 2 | A: OPS için form oluştur, 2 soru ekle (biri mevzuat maddesine bağlı) | Sorular sırayla, madde etiketiyle listelenir |
| 3 | A: 6 aylık program eklemeyi dene | "Program en az 12, en çok 24 aylık dönemi kapsamalı" |
| 4 | A: 12 aylık program ekle | Taslak olarak görünür |
| 5 | A: B'yi (OPS idari sorumlusu) baş denetçi yaparak denetim planla (B'ye de yetki verilmiş olsun) | "Denetçi kendi idari sorumluluğundaki sahayı denetleyemez" |
| 6 | A: Yetkisi olmayan birini baş denetçi yap | "Baş denetçinin bu sahada denetçi yetkisi yok" |
| 7 | A: D ile planlı denetim planla | D'nin Görevlerim'inde denetim işi |
| 8 | A: Denetimi gerekçesiz / ilk tarihten 3 aydan sonraya ertele | İkisi de reddedilir; gerekçeli ve 3 ay içinde ertelenir, iş vadesi değişir |
| 9 | D: Program onaysızken "Denetimi başlat" | "Programı onaylanmamış denetim başlatılamaz" |
| 10 | A: Programı onaylamayı dene | Düğme görünmez / "Programı sorumlu müdür onaylar" |
| 11 | C: Programı onayla | "Sorumlu müdür onaylı"; A'nın Görevlerim'inde her çeyrek için SHGM bildirim işi |
| 12 | D: Denetimi başlat | Form soruları denetime kopyalanır |
| 13 | D: Bir soruyu "Uygunsuz" işaretle, raporlamayı dene | "Bulguya bağlanmamış 1 uygunsuzluk/gözlem var" |
| 14 | D: "Bu satır için bulgu aç" ile bulgu aç | Saha, madde ve kanıt hazır gelir; bulgu açılır, satıra bağlanır, bulgu ayrıntısında denetim numarası görünür |
| 15 | D: Rapor özetiyle raporla | Durum "Raporlandı"; D'nin denetim işi tamamlanır; form artık değiştirilemez |
| 16 | A: Denetim programı > Saha durumu | Son denetim bugün, sınır bugünden 24 ay sonra, "Süresinde" |
| 17 | A: Başka bir planlı denetimi gerekçesiz / gerekçeyle iptal et | Gerekçesiz reddedilir; gerekçeyle iptal edilir, iş kapanır |
| 18 | A: Formdan bir soruyu pasifleştir | Raporlanmış denetimin formu değişmez |

Sonuç: ______  Uygulayan: ______  Tarih: ______  İmza: ______

## PR 3 eki: uyum matrisi bağlantısı ve çıktılar

| # | Adım | Beklenen |
|---|---|---|
| 19 | Uyum matrisi > "Denetim / bulgu: Denetimde kontrol edilmiş" | Yalnız raporlanmış denetimde kontrol edilen maddeler; madde altında "Denetim gg.aa.yyyy" |
| 20 | Açık bulgusu olan maddede "1 açık bulgu" rozetine tıkla | Bulgular listesi o madde süzgeciyle açılır |
| 21 | Bulgular > "Excel'e aktar (CSV)" | Ekrandaki süzgeçlerle CSV iner; Excel'de Türkçe karakterler ve sütunlar doğru |
| 22 | Raporlanmış denetimde "Rapor çıktısı (PDF)" > Yazdır | Kontrol formu, bulgular ve imza alanlarıyla A4 çıktı |
| 23 | Bir bulgunun vadesi geçince (pazartesi taraması) | Sorumlu müdüre eskalasyon e-postası; Bulgular sayfasında 9(16) uyarısı |
