# Sunum metni — Vaka 23: Uyarlanabilir Çoklu Model Oylaması (≈5 dakika)

Bu metindeki tüm sayılar gerçek çalıştırmalardan alınmıştır. Benchmark sayıları 14 Aralık 2026 koşusuna
aittir ve [results/SUMMARY.md](../results/SUMMARY.md) dosyasındadır. Canlı demo sayıları 10 Aralık 2026'daki
`--demo-live` çıktısından gelir. Sunumda yeniden çalıştırınca gecikmeler biraz farklı çıkabilir.

## 1. Çelişki (30 sn)

> “Bir Ruby programının çıktısını bir karar modeline soruyoruz. Tek model hızlı ama yanılıyor. İki modele
> sorup oylarsak doğruluk artıyor, ama her kararda gecikme, istek kotası ve token iki katına çıkıyor.
> İyileşen parametre doğruluk, bozulan parametreler gecikme ve kaynak tüketimi. Bu bir teknik çelişki.”

## 2. Neden her seferinde iki model sorun? (30 sn)

> “Benchmark'ta tam oylama (B) her koşuda 60 model-vaka değerlendirmesi ve 7642 girdi tokeni harcadı.
> Tek model (A) 30 değerlendirme ve 3821 token harcadı. Ortalama süre 338 ms'den 869 ms'ye çıktı (30 vaka). Ama
> vakaların çoğunda birinci model zaten çok emin.”

## 3. TRIZ çözümü: koşulda ayırma (45 sn)

> “İkinci modeli her zaman değil, yalnızca birincil modelin güveni 0,80'in altındaysa veya en yüksek
> olasılıkta eşitlik varsa çağırıyoruz. Bu koşulda ayırmadır. Oylama katmanı iki bağımsız çağrının
> olasılıklarının ortalamasını alır; bu da sistem seviyesinde ayırmadır. Eşik 0,80 başlangıç tercihimiz;
> sonuçlara bakarak ayarlamadık.”

## 4. Canlı demo (2 dk)

```powershell
ruby uygulama.rb --demo-live --plain
```

Bu komut en fazla 6 ücretsiz istek gönderir. 10 Aralık'taki gerçek çıktı:

| Vaka | Durum | Birincil güven | İkinci görüş | Karar | Sonuç | Gecikme |
| - | - | - | - | - | - | - |
| c01 (`select`/`map`/`it`) | Yüksek güven | 0,997 | Hayır | `[20, 40]` | Doğru | 247,9 ms, 1 çağrı |
| c22 (`in` önceliği) | Düşük güven | 0,491 | **Evet** | `true` | Yanlış | 558,4 ms, 2 çağrı (291,9 + 265,7 ms) |
| c30 (özel hata mesajı) | Hiçbiri | 0,954 (`hicbiri`) | Hayır, hemen çekimser | Hiçbiri | Doğru | 244,0 ms, 1 çağrı |

Söylenecekler:

- **c01:** “Model %99,7 emin, ikinci modele sorulmadı. Tek çağrı ve yaklaşık 250 ms.”
- **c22:** “Güven 0,49, eşiğin altında. Sistem ikinci görüş istedi ve iki dağılımın ortalamasını aldı.
  Birleşik dağılım yine yanlış seçeneği (`true`) seçti. Atama `in` işlecinden önce bağlanır, doğru cevap
  hash'in kendisidir. Oylama her hatayı düzeltmez.”
- **c30:** “Birincil model Hiçbiri dedi. Kural gereği hemen çekimser kalıyoruz ve uydurma bir cevap
  üretmiyoruz. Bu vakada doğru cevap gerçekten Hiçbiri.”
- **Gecikme:** “Gecikme `CLOCK_MONOTONIC` ile uçtan uca ölçüldü; fiyat kontrolü ölçüme dahil değil.”

İnternet yoksa veya 429 alınırsa çevrimdışı demoyu açın ve **simülasyon olduğunu söyleyin**:

```powershell
ruby uygulama.rb --demo-offline --plain
```

Ekranın başındaki “ÇEVRİMDIŞI SİMÜLASYON” uyarısını gösterin: olasılıklar elle yazılmış fikstürlerdir ve
gecikme ölçülmez.

## 5. Benchmark tablosu ve bulgular (1 dk)

```powershell
ruby uygulama.rb --results
```

| | A Tek model | B Tam oylama | C Uyarlanabilir |
| - | - | - | - |
| Doğruluk | %50,0 | **%66,7** | %56,7 |
| Ortalama süre (30 vaka) | **338 ms** | 869 ms | 817 ms |
| Model-vaka değerlendirmesi | 30 | 60 | 40 |
| İkinci görüş | %0 | %100 | %33,3 |

> “Dürüst sonuç şu: Uyarlanabilir oylama, tam oylamaya göre değerlendirmeyi %33 ve tokeni %32 azalttı.
> Ortalama süre yalnızca %6 azaldı ve bu fark gürültü düzeyinde: C beş koşunun dördünde daha hızlıydı, ama
> bir koşuda tek bir yavaş istek yüzünden B'den yavaştı. Doğruluk tarafında C, kazancın yalnızca %40'ını
> korudu; B'den 10 puan geride. Nedeni şu: Flash modeli 7 vakada 0,80 üstü güvenle yanıldı, c16'da 0,991
> ile. Güven iyi kalibre değilse koşullu ayırma bu hataları göremez. Beş koşunun doğrulukları aynı, çünkü
> modeller neredeyse belirlenimci: 25 isteğin 24'ü aynı olasılıkları verdi.”

## 6. Sınırlamalar (30 sn)

- Jev çağrılmadı. Aynı Decisions sözleşmesini uygulayan ücretsiz Perplexity modelleri kullanıldı.
- İki model aynı sağlayıcıdan geliyor; 6 vakada ikisi de aynı yanlış cevabı verdi.
- Toplu istek nedeniyle C, B ile aynı sayıda HTTP isteği gönderiyor (2).
- B sıralı çalışıyor; paralel B ölçülmedi.
- Veri seti 30 vakadan oluşuyor; istatistiksel anlamlılık iddiası yok.
- Ücretsiz modeller dakikada 20, günde 50 istekle sınırlı; tam benchmark günlük hakkın yarısını kullanıyor.
