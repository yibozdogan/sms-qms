# Kabul testi: tedarikçi denetimi kontrol listeleri ve aylık takvim

Ön koşul: `/saglayicilar/ayarlar` ekranında dört sahanın sorumlusu girilmiş, bir denetçiye dispatch sahasında yetki verilmiş, bir dispatch firması eklenmiş olmalı. Direktör: Emniyet ve Uyumluluk İzleme Direktörü.

| No | Yapan | Adım | Beklenen |
|---|---|---|---|
| 1 | Direktör | Tedarikçi denetimi > Denetim takvimi açılır | İçinde bulunulan ay, pazartesiyle başlayan takvim olarak açılır; bugün işaretlidir |
| 2 | Direktör | Oklarla önceki ve sonraki aya, sonra Yıl düğmesine geçilir | Ay adı ve günler değişir; Yıl'da firma ve ay tablosu görünür |
| 3 | Direktör | Bir denetim planlanır, takvimde o ay açılır | Firma, planlanan günün kutusunda görünür; tıklanınca denetim açılır |
| 4 | Direktör | Telefon genişliğinde aynı ay açılır | Takvim ekrana sığar, günlerde renkli işaret, altında o ayın listesi görünür |
| 5 | Direktör | Kontrol formları ve denetçiler ekranında dört listenin `_TR.md` dosyası birlikte yüklenir | Dört liste "yürürlük onayı bekliyor" yazısıyla gelir: 018'de 25, 019'da 28, 020'de 21, 021'de 22 madde |
| 6 | Direktör | Aynı listenin İngilizce dosyası yüklenir | "Türkçe belge yükleyin" uyarısı çıkar, hiçbir şey yüklenmez |
| 7 | Direktör | CL-QM-021 ileri bir yürürlük tarihiyle etkinleştirilmek istenir | Tarih seçilemez |
| 8 | Direktör | CL-QM-021 onay kaydı yazılıp etkinleştirilir | "Yürürlükte: CL-QM-021 Rev.00" yazar; teyit eden ve onay kaydı görünür |
| 9 | Direktör | CL-QM-021 Rev.00 yeniden yüklenir | "yürürlüğe alınmış" uyarısı çıkar |
| 10 | Denetçi | Dispatch denetimi başlatılır | 22 madde iki bölüm başlığı altında, dayanaklarıyla görünür; madde numaraları listeyle aynıdır |
| 11 | Denetçi | Ek soru ve dayanağı yazılıp eklenir | "Ek sorular" bölümünde 23. madde olur; önceki yanıtlar korunur |
| 12 | Denetçi | Bir maddeye UD ve seviye, ötekilere yanıt verilip denetim bitirilir | Bulgu açılır; bulgu sayfasında ve F-QM-008'de "Dayandığı gereklilik" maddenin dayanağıdır |
| 13 | Direktör | F-QM-013 açılır | "Kontrol listesi" satırında CL-QM-021 Rev.00 yazar; maddeler bölümlere ayrılmıştır |
| 14 | Denetçi | Kontrol formları ve denetçiler ekranı açılır | Listeler okunur; yükleme ve etkinleştirme düğmesi görünmez |
