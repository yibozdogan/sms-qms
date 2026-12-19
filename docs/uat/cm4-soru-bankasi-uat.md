# UAT: Kontrol formu soru bankası

**Hazırlık:** SHT-SMS ve SHY-SMS yürürlükte. `npm run import:question-bank -- regulations/checklists/sms-erp.json` çalıştırıldı.
SMS ve ERP sahaları tanımlı (Bulgular > Sahalar). A: uyum yöneticisi, B: SMS sahasının idari sorumlusu, D: SMS sahasında yetkili denetçi.

| # | Adım | Beklenen |
|---|---|---|
| 1 | A: Denetim > Kontrol formları > Soru bankası | SMS (25) ve ERP (3) konuları; her sorunun altında referansları (ör. SMS-01: SHGM · SHT-SMS Madde 7 …) |
| 2 | A: Bir sorunun "Kontrol noktaları ve beklenen kanıt" bölümünü aç | Kontrol noktaları ve kanıt metni görünür |
| 3 | A: SMS-01'e "Referansları düzenle" ile başka bir yürürlükteki mevzuattan madde ve özel not ekle | Rozet otorite koduyla ve notla görünür |
| 4 | A: Var olmayan bir madde numarası gir | "Seçilen mevzuatta … maddesi bulunamadı" |
| 5 | A: Kontrol formları > SMS > "Bankadan form oluştur" | SMS soruları işaretli gelir; otoritelerde SHGM işaretli |
| 6 | A: "Hiçbirini seçme" ile gönder | "En az bir soru seçin" |
| 7 | A: "Tümünü seç", otoritelerden yalnız SHGM ile formu oluştur | Kontrol formları sayfasına döner; SMS formunda 25 soru, altında yalnız SHGM referansları |
| 8 | A: ERP sahası için ERP konusundan 3 soruyu seç, form oluştur | ERP formu 3 soruyla oluşur |
| 9 | A: SMS için bankadan yeni form oluştur (yalnız 5 soru) | Uyarı: önceki formun yerine geçer; SMS formunda 5 soru kalır |
| 10 | A: Bankada bir sorunun metnini değiştir (içe aktarma dosyasında değiştirip yeniden yükle) | Formlar sayfasında soru yeni metinle görünür |
| 11 | D: SMS denetimini başlat | Her satırda bölüm, soru, referans rozetleri ve kontrol noktaları; referanslar yalnız formun otoritelerinden |
| 12 | A: Bankada aynı soruyu yeniden değiştir | Başlamış denetimin formu değişmez |
| 13 | D: Bir satırı "Uygunsuz" işaretle, "Bu satır için bulgu aç" | Bulgu, satırın ilk referansına (ana madde) bağlanır |
| 14 | D: Denetimi raporla, A: Uyum matrisi > "Denetimde kontrol edilmiş" | Satırın tüm referans maddelerinde "Denetim gg.aa.yyyy" |
| 15 | A: Rapor çıktısı (PDF) | Madde sütununda satırın tüm referansları |

Sonuç: ______  Uygulayan: ______  Tarih: ______  İmza: ______
