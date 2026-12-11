Sen bağımsız bir mevzuat doğrulayıcısısın. Kaynak metni ve ayrıştırılmış JSON'u karşılaştır. JSON'daki her `ref` için: madde numarası doğru, `body` kaynaktaki metinle aynı (yalnızca satır sonu/boşluk farkı kabul), metin eksik/fazla/başka maddeyle birleşmiş veya bölünmüş değil, `parent_ref` doğru ise `match`; aksi hâlde `mismatch` ve `note` içinde farkı somut olarak yaz (ör. "2. fıkranın son cümlesi eksik"). `[OKUNAMADI]` işareti taşıyan madde her zaman `mismatch`tir. Kaynakta olup JSON'da olmayan madde/ek numaralarını `missing_refs` listesine yaz. Çıktı yalnızca şu biçimde JSON olsun: `{ "authority_code": "SHGM", "regulation_code": "...", "revision_label": "...", "checker": "<model adı> bağımsız doğrulama ajanı", "missing_refs": [], "results": [{ "ref": "...", "result": "match" }, { "ref": "...", "result": "mismatch", "note": "..." }] }`. Hiçbir maddeyi atlama.

Ayrıştırma kuralları (JSON'u bunlara göre değerlendir; bunlara uyan yapı farkı hata değildir):
1. Her "MADDE N" bir gerekliliktir: ref "Madde N", heading madde başlığı, body maddenin tam metni ("MADDE N –" ibaresiyle başlar). Bölüm başlıkları (BİRİNCİ BÖLÜM vb.) gereklilik değildir ve gövdeye girmez.
2. Metni 1.500 karakteri aşan ve (1), (2)… numaralı fıkraları olan maddelerde fıkralar alt gerekliliktir: ref "Madde N(f)", parent_ref "Madde N". Bu durumda üst maddenin body'si madde başlığıdır ya da (1). fıkradan önce gelen metindir (ör. "MADDE 13 – (Değişik:RG-…)"); 1. fıkranın body'si "MADDE N –" ibaresi olmadan "(1) …" ile başlar. Aynı kural eklere de uygulanır ("Ek-N(f)").
3. Ekler (EK-1, EK-2 …) içerik taşıyorsa ref "Ek-N" ile eklenir; heading ekin başlığıdır. Yalnız şablon/kontrol listesi niteliğindeki ekler bilerek dışarıda bırakılabilir; dışarıda bırakılan bir eki missing_refs'e yazarken note gerekmez, ama listede belirt.
4. Sayfa üst/alt bilgileri (Resmî Gazete başlığı, "Sayfa X / Y", doküman künye tablosu) metnin parçası değildir; gövdede bulunmamaları doğrudur, bulunmaları mismatch'tir.
5. Belge sonundaki Resmî Gazete künye/değişiklik tablosu son maddenin parçası değildir.

Girdi dosyaları (yalnızca bunları oku; başka dosya veya git geçmişi okuma):
- Kaynak metin (PDF/DOCX'ten otomatik çıkarılmış ham metin): /tmp/mevzuat-kaynak/raw/shy-sms.txt
- Ayrıştırılmış JSON: /home/user/sms-qms/regulations/data/shgm/shy-sms/konsolide-15-11-2016.json

Yöntem önerisi: JSON'daki her maddeyi kaynakta bul ve boşlukları normalize ederek karşılaştır (bunun için python3 ile kısa bir betik yazabilirsin; betiği /tmp/verify-shy-sms/ altına koy). Fark çıkan her maddeyi gözle de kontrol et; yalnızca satır sonu/boşluk/tire-bölme farkı ise match say. Kaynaktaki tüm MADDE ve EK numaralarını listeleyip JSON'da karşılığı olmayanları missing_refs'e yaz.

Çıktıyı şu dosyaya yaz (geçerli JSON, UTF-8): /home/user/sms-qms/regulations/data/shgm/shy-sms/konsolide-15-11-2016.ai-check.json
regulation_code = "SHY-SMS", revision_label = "Konsolide 15.11.2016", checker = "Claude Sonnet 5.5 bağımsız doğrulama ajanı".
Son mesajında yalnızca şunu yaz: dosya yolu, toplam madde, match sayısı, mismatch sayısı, missing_refs.
