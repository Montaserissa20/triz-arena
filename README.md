# Güven Tabanlı Uyarlanabilir Çoklu Model Oylaması

**Adaptive Multi-Model Voting** — YZM379 Ruby ve Modern Web Mimarisi, **Vaka 23: Çoklu model oylaması**
Öğrenci: Elmontaser Bellah Ahmed Ali Issa · Ödev konsepti: YZM379, **Dr. Nurettin Şenyer**

## Vaka Kartı

| | |
| - | - |
| **Problem** | Bir Ruby kod parçasının ne yazdıracağına veya hangi hatayı yükselteceğine otomatik karar vermek. Tek karar modeli hızlıdır ama yanılabilir; her kararı iki modele sormak doğruluğu artırır, fakat gecikmeyi, istek kotasını ve maliyeti büyütür. |
| **Kim acı çekiyor?** | Ruby sınavlarını ve kod incelemesini otomatikleştiren eğitim/CI araçlarını işleten ekipler ve sonuçları bekleyen öğrenciler/geliştiriciler. |
| **İyileşen parametre** | Karar doğruluğu (%) |
| **Bozulan parametreler** | Gecikme (ms), maliyet ve kaynak tüketimi (istek, model-vaka değerlendirmesi, token) |
| **TRIZ çözümü** | **Koşulda ayırma:** ikinci görüş yalnızca birincil model emin değilken istenir. **Sistem seviyesinde ayırma:** tek modele bağlı kalmak yerine bağımsız model çağrıları bir oylama katmanında birleştirilir. |
| **Jev / System 1 karar noktası** | “Bu Ruby 3.4 programı çalıştırılınca sonuç ne olur?” sorusu, kapalı bir seçenek kümesi üzerinde `choice` kararıdır. TypeSafe Jev **çağrılmadı**; aynı yapılandırılmış sözleşmeyi uygulayan ücretsiz Perplexity Decider modelleri kullanıldı. |
| **Kapalı seçenekler** | `a`–`d` (çıktı veya hata sınıfı) + her vakada açık **`hicbiri` (Hiçbiri)** |

## Öncesi / Sonrası Ölçümleri

**Gerçek canlı ölçüm**, 14 Aralık 2026 (Türkiye saatiyle 00:26; UTC 13 Aralık 21:26), Windows 11, Ruby 3.4.7. Her biri 30 vakalık 5 koşu yapıldı; her koşuda
üç strateji aynı 30 vakayı değerlendirdi ve sıra koşudan koşuya döndürüldü. Toplam 25 HTTP çıkarım isteği
gönderildi. Birincil model `perplexity/pplx-decider-flash-v1.3:free`, ikincil model
`perplexity/pplx-decider-v1.3:free`, güven eşiği 0,80. Tüm sayılar
[results/SUMMARY.md](results/SUMMARY.md) dosyasından alınmıştır. Bu dosya [results/benchmark.json](results/benchmark.json)
verisinden otomatik üretilir.

| Ölçüt (5 koşu, ortalama ± s.s.) | A: Tek model (öncesi) | B: Tam çoklu oylama (TRIZ öncesi) | C: Uyarlanabilir oylama (TRIZ sonrası) |
| - | - | - | - |
| Doğruluk % | 50,0 ± 0,0 | **66,7 ± 0,0** | 56,7 ± 0,0 |
| Yanıtlanan vakalarda doğruluk % | 50,0 | 69,0 | 58,6 |
| Kapsama % | 100,0 | 96,7 | 96,7 |
| Doğru / yanlış / çekimser | 15 / 15 / 0 | 20 / 9 / 1 | 17 / 12 / 1 |
| Gerçek süre, 30 vaka (ms) | **338,0 ± 32,4** | 868,6 ± 158,0 | 816,6 ± 256,3 |
| Vaka başına süre (ms, **amortize**) | 11,3 | 29,0 | 27,2 |
| HTTP istek / koşu | 1 | 2 | 2 |
| Model-vaka değerlendirmesi / koşu | 30 | 60 | 40 |
| İkinci görüş oranı | %0 | %100 | %33,3 |
| Girdi token / koşu | 3821 | 7642 | 5171 |
| Bildirilen ücret (`usage.cost`) | 0 | 0 | 0 |

Koşu bazında gerçek süreler (ms):

| Strateji | r1 | r2 | r3 | r4 | r5 |
| - | - | - | - | - | - |
| A | 320,0 | 378,5 | 325,1 | 364,8 | 301,4 |
| B | 750,7 | 781,7 | 813,6 | 854,1 | 1142,8 |
| C | 1250,5 | 690,4 | 685,4 | 842,2 | 614,7 |

Doğruluk ve her vakadaki karar beş koşunun hepsinde aynıydı. 25 isteğin 24'ü aynı girdiye aynı olasılıkları
döndürdü. Tek istisna r3'teki B stratejisinin Flash isteğidir: 30 vakanın hepsinde farklı olasılıklar verdi
(en büyük fark c29'da 0,287), ama hiçbir vakada en olası seçenek değişmedi.

Bu benchmark daha önce 10 Aralık 2026'da da çalıştırıldı. O koşuda doğruluk, token ve istek sayıları
aynıydı; süreler daha kısa ve daha kararlıydı (ortalama A 299,0, B 796,0, C 681,5 ms). Bu README, en son
yapılan 14 Aralık koşusunu kullanır. 10 Aralık verileri git geçmişinde (`ca5232a`) durur.

| Karşılaştırma | Doğruluk farkı | Süre | Model-vaka değerlendirmesi | Girdi token | HTTP istek |
| - | - | - | - | - | - |
| A → B (tek → tam oylama) | **+16,7 yp** | +%157,0 | +%100 | +%100 | +%100 |
| B → C (tam → uyarlanabilir) | **−10,0 yp** | −%6,0 | **−%33,3** | **−%32,3** | %0 |
| A → C (tek → uyarlanabilir) | +6,7 yp | +%141,6 | +%33,3 | +%35,3 | +%100 |

**Bulgu (karışık sonuç):** Uyarlanabilir oylama, tam oylamaya göre model değerlendirmesini %33 ve tokeni %32
azalttı. Ortalama süreyi ise yalnızca %6 azalttı ve bu fark gürültü düzeyindedir. C beş koşunun dördünde
B'den hızlıydı, ama r1'de Flash isteği 902 ms sürdüğü için C (1250,5 ms) B'den yavaştı. Ortalamalar
arasındaki fark (52 ms), standart sapmalardan (158 ve 256 ms) çok küçüktür; bu yüzden C'nin süre avantajı bu
ölçümle kanıtlanmış sayılmaz. Buna karşılık C, tam oylamanın doğruluk kazancının yalnızca 6,7/16,7'sini
(%40) korudu.
Kayıp ölçülebilir bir nedene bağlı. Birincil Flash modeli 7 vakada en az 0,80 güvenle yanıldı:
c05, c11, c12, c16, c21, c24, c29. Eşik bu vakaları yakalayamadı. Bu nedenle bu veri setinde **en doğru
strateji B'dir**; C ise kaynak kullanımını azaltan bir ara noktadır. Ayrıntılar
[Yapamadıklarım](#yapamadıklarım) bölümündedir.

## Çalıştırma

Gereken: Ruby 3.4 (Windows için [RubyInstaller](https://rubyinstaller.org/)), ek gem yok.
Aşağıdaki komutlar Windows PowerShell'de depo klasöründen çalıştırılır.

```powershell
ruby -v
```

Anahtar değişkeninin var olduğunu, değerini yazdırmadan kontrol edin (kurulum: [docs/TRIZ_ARENA_TR.md](docs/TRIZ_ARENA_TR.md#windows-powershell)):

```powershell
Test-Path 'Env:triz-arena'
```

İnternet ve anahtar gerektirmeyen testler:

```powershell
ruby -w -e "Dir.glob('test/test_*.rb').sort.each { |f| require File.expand_path(f) }"
```

Altın etiketleri yürüterek yeniden doğrulama (ağ kullanmaz):

```powershell
ruby uygulama.rb --verify-data
```

Etkileşimli menü (canlı):

```powershell
ruby uygulama.rb
```

Canlı demo (3 vaka, en fazla 6 ücretsiz istek):

```powershell
ruby uygulama.rb --demo-live --plain
```

Çevrimdışı demo (SİMÜLASYON, ağ ve anahtar gerekmez):

```powershell
ruby uygulama.rb --demo-offline --plain
```

Beş koşuluk canlı benchmark (en fazla 25 ücretsiz istek; `results/` dosyalarının üzerine yazar):

```powershell
ruby uygulama.rb --benchmark-live --runs 5 --pause 20 --plain
```

Kayıtlı ölçümleri gösterme:

```powershell
ruby uygulama.rb --results
```

Diğer seçenekler: `--threshold 0.8`, `--max-requests N` (iki istemcinin ortak bütçesi), `--case c05`, `--plain`.
Önceki ödev hâlâ `ruby yenilik.rb` ile çalışır.

## Yapamadıklarım

- **TypeSafe Jev kullanılmadı.** Jev ücretlidir (`typesafe/jev-1.14`); ödev için ücretli API kullanımı yasaktır.
  Bunun yerine aynı OpenRouter Decisions `choice` sözleşmesini uygulayan iki ücretsiz Perplexity modeli
  kullanıldı. Bu proje Jev hakkında ölçüm veya iddia içermez.
- **İki model aynı sağlayıcı ailesinden (Perplexity).** Hatalar bağımsız değil: 6 vakada (c06, c07, c16, c18,
  c21, c24) iki model de aynı yanlış seçeneği en olası buldu. Bu, oylamanın kazancını sınırlar.
- **Olumsuz sonuç:** C, B'den 10 yüzde puan daha az doğru. Flash modelinin güveni bu görevde iyi kalibre
  değil. Eşik (0,80) baştan seçildi ve sonuçlar görüldükten sonra **ayarlanmadı**. Sonradan yapılan bir
  gözlem: c16'da Flash 0,991 güvenle yanıldı, yani makul hiçbir eşik bu hatayı yakalayamazdı.
- **İstek sayısı azalmadı.** Toplu (batch) istek kullanıldığı için tek bir belirsiz vaka bile ikinci isteği
  gerektiriyor. C, B ile aynı sayıda HTTP isteği gönderdi (2). Tasarruf model-vaka değerlendirmesi, token ve
  süre tarafında.
- **Gecikme karşılaştırması B'nin sıralı çalışmasına bağlı.** B iki modeli sırayla çağırır. Paralel bir B
  muhtemelen C'den hızlı olurdu (30 vakalık isteklerin ortalama süreleri: Flash 378 ms, standart model
  532 ms). Paralel B ölçülmedi.
- **Beş koşu bağımsız örnek değil.** Modeller neredeyse belirlenimci davrandı (25 isteğin 24'ü aynı
  olasılıkları verdi); koşular esas olarak gecikme değişkenliğini ölçüyor. 30 vakalık veri setiyle istatistiksel anlamlılık iddia edilmez.
- **Toplu ve tekil istekler farklı olasılık veriyor.** Örneğin c22 için Flash toplu istekte 0,448, tekil
  canlı demoda 0,491 verdi. Benchmark toplu, menü ve demo tekil istek kullanır.
- **Ücretsiz API sınırları.** OpenRouter'ın [limit belgesine](https://openrouter.ai/docs/api/reference/limits)
  göre `:free` modeller dakikada 20 istekle sınırlıdır. Günlük sınır, hiç kredi almamış hesaplar için 50
  istek, en az 10 $ kredi almış hesaplar için 1000 istektir. Günlük sayaç 00:00 UTC'de (Türkiye saatiyle
  03:00) sıfırlanır. Bu projenin hesabı ücretsiz katmanda olduğu için günlük sınır 50 istektir. Tam
  benchmark (25 istek) bu sınırın yarısını kullanır. Geliştirme oturumunda 35 hakkın 30'u kullanıldı
  (1 duman testi, 25 benchmark, 4 demo); 14 Aralık benchmark'ı ayrıca 25 istek kullandı. 429 alınmadı. Ücretsiz uç nokta ileride kaldırılabilir.
- **Ücret doğrulaması.** Ücret üç yoldan doğrulandı: her yanıttaki `usage.cost` alanı (hepsi 0), herkese
  açık fiyat listesi (0) ve 14 Aralık 2026'da OpenRouter'ın `GET /api/v1/key` ucundan okunan anahtar
  durumu. Bu kontrol çıkarım isteği değildir ve günlük kotadan düşmez; toplam, aylık ve günlük kullanım
  0 göründü. Tablodaki SİMÜLE maliyet gerçek değildir.
- **Veri seti kapsamı.** 30 vaka, 5 iş yükü, 5 gerçek Hiçbiri vakası; Ruby 3.4'e özgü davranışlar ağırlıklı.
  Vakalar bu çalışmada hazırlandı ve yalnızca Ruby 3.4.7 ile yürütülerek doğrulandı; bağımsız bir insan
  incelemesinden geçmedi.
- **Oyun modu ve etkileşimli menü** canlı modelle elle denenmedi; bu akışlar sahte (fake) modellerle
  otomatik test edildi. Canlı akış `--demo-live` ile doğrulandı. Linux'ta yalnızca CI testleri koşar.

## Mimari

```
uygulama.rb ── lib/voting_app.rb (menü, oyun, demo)
                 ├─ lib/voting.rb            A/B/C stratejileri, oylama formülü
                 │    └─ lib/decision_client.rb ── ağ erişimi yalnızca burada (iki ücretsiz model)
                 │         ├─ lib/request_guard.rb  ortak istek bütçesi + maliyet kilidi
                 │         └─ lib/strict_json.rb    yinelenen anahtarları reddeden JSON
                 ├─ lib/voting_benchmark.rb  5 koşu, sıra döndürme, ölçüm
                 ├─ lib/evaluation.rb        doğru / yanlış / çekimser, istatistik
                 ├─ lib/result_store.rb      JSON + CSV + JSON'dan üretilen SUMMARY.md
                 ├─ lib/case_library.rb      data/cases.json (girdi) ve data/gold.json (yalnız değerlendirme)
                 ├─ lib/gold_verifier.rb     altın etiketleri alt süreçte yürüterek doğrular
                 ├─ lib/fixture_client.rb    ÇEVRİMDIŞI SİMÜLASYON ve replay istemcileri
                 └─ lib/voting_report.rb, lib/game_score.rb, lib/prompt.rb
```

Ruby öğeleri: `Data.define` (`RubyCase`, `Decision`, `Run`, `RequestRecord`, `BatchResult`), sahte modeller
için bağımlılık enjeksiyonu ve ördek tipleme (`decide_batch`, `preflight`), `Process::CLOCK_MONOTONIC`,
`Integer(..., 10, exception: false)`. Kodda `sort_by`, `max_by`, `detect`, `filter_map`, `sum` ve `tally`
kullanıldı. Monkey patching, `method_missing` ve harici gem yoktur.

## TRIZ gerekçesi

Fiziksel çelişki şudur: ikinci model hem çağrılmalı (doğruluk için) hem çağrılmamalı (gecikme ve kaynak
için). Ayırma ilkeleri bu çelişkiyi zaman, uzay, koşul veya sistem seviyesinde böler
([MATRIZ](https://wiki.matriz.org/docs/triz/problem-solving-tools-5890/contradictions/physical-contradiction-6056/algorithm-for-resolving-physical-contradictions/),
[Bukhman 2021](https://link.springer.com/chapter/10.1007/978-981-16-1041-7_7),
[TRIZ Consulting](https://www.triz.co.uk/blog/what-are-contradictions)).

- **Koşulda ayırma:** “İkinci model çağrılır” koşulu, birincil modelin güveninin eşiğin altında olmasıdır
  (`confidence < 0,80`) veya en yüksek olasılıkta eşitlik olmasıdır. Emin olunan vakalar tek modelle biter.
- **Sistem seviyesinde ayırma:** Tek tek modeller yanılabilir. Sistem düzeyindeki karar ise iki bağımsız
  çağrının oylamasıdır.

## Değerlendirme yöntemi ve formüller

Stratejiler:

- **A, tek model:** Birincil modelin en olası seçeneği seçilir. Seçenek `hicbiri` ise veya eşitlik varsa
  çekimser kalınır.
- **B, tam oylama:** Her vaka için iki model de çağrılır (sırayla). Herhangi bir model `hicbiri` seçerse, bir
  yanıt geçersizse veya eşitlik varsa çekimser kalınır.
- **C, uyarlanabilir oylama:** Önce birincil model çağrılır. Birincil `hicbiri` seçerse karar hemen
  çekimserdir. Güven en az 0,80 ve en yüksek seçenek tekse birincil karar kabul edilir. Aksi halde
  **yalnızca bu vakalar** ikincil modele toplu olarak sorulur ve iki dağılım birleştirilir.

Oylama formülü (eşit ağırlık):

```
birleşik(seçenek) = (p_birincil(seçenek) + p_ikincil(seçenek)) / 2
güven             = birincil dağılımdaki en yüksek olasılık
```

Güven, API'nin isteğe bağlı `confidence` alanı değil, doğrulanmış dağılımdaki en yüksek olasılıktır. Bu
yöntem belgelenmiş sözleşmeye dayandığı için tekrarlanabilir. `confidence` alanı da kayıtlarda saklanır.
**Eşik 0,80 bir başlangıç mühendislik tercihidir.** Bilimsel olarak bulunmuş en iyi değer değildir;
`--threshold` ile değiştirilebilir ve final ölçüm için sabit tutuldu.

Sonuç sınıfları:

- **Doğru:** Karar altın etiketle aynıdır. Gerçek bir Hiçbiri vakasında `hicbiri` kararı doğru sayılır.
- **Yanlış:** Altın etiketten farklı somut bir seçenek seçilmiştir.
- **Çekimser:** Karar yoktur (eşitlik, hata veya geçersiz yanıt) ya da yanıtlanabilir bir vakada `hicbiri`
  seçilmiştir. Taşıma hataları hiçbir zaman “doğru Hiçbiri” sayılmaz.

Ölçütler: doğruluk = doğru / toplam; yanıtlanan doğruluk = doğru / (doğru + yanlış); kapsama =
(doğru + yanlış) / toplam.

Ölçüm düzeni:

- **Süre:** Stratejinin `Process.clock_gettime(Process::CLOCK_MONOTONIC)` ile ölçülen gerçek duvar saati
  süresidir. Fiyat kontrolleri ölçüm dışında, her koşudan önce yapılır.
- **Sıra:** Strateji sırası koşular arasında A>B>C, B>C>A, C>A>B şeklinde döner. Koşular arasında 20 sn
  beklenir; bu bekleme ölçüme dahil değildir.
- **Toplu istek:** Her strateji kendi isteklerini gönderir; 30 vaka tek istekte adlandırılmış `choice`
  soruları olarak sorulur.
- **Durma:** İstek düzeyinde ilk hata (429, zaman aşımı, ücret kilidi vb.) benchmark'ı durdurur. Kısmi
  sonuç `incomplete` olarak saklanır; ortalamalara yalnızca tamamlanan koşular girer.

## Veri seti

[data/cases.json](data/cases.json) modele gönderilen girdileri içerir: vaka kimliği, iş yükü, kod ve
seçenekler. [data/gold.json](data/gold.json) ise yalnızca değerlendirmede okunan altın cevap ve açıklamaları
içerir. Testler, istek gövdelerinde altın veri bulunmadığını doğrular.

| İş yükü | Konu | Vaka |
| - | - | - |
| W1 | Diziler ve Enumerable | c01–c06 |
| W2 | Hash, Symbol ve nil | c07–c12 |
| W3 | Bloklar, Proc ve lambda | c13–c18 |
| W4 | Desen eşleme | c19–c24 |
| W5 | İstisnalar ve Ruby 3.4 yenilikleri | c25–c30 |

Gerçek Hiçbiri vakaları c06, c12, c18, c24 ve c30'dur. Doğru cevapların konumu dağıtılmıştır
(a:5, b:8, c:7, d:5). [lib/gold_verifier.rb](lib/gold_verifier.rb), depodaki **incelenmiş sabit
fikstürleri** ayrı bir Ruby sürecinde (`tools/run_case.rb`) API anahtarı olmadan çalıştırır ve her altın
etiketi gözlenen çıktı veya hata sınıfıyla karşılaştırır. Ruby 3.4.7'de sonuç 30/30 uyumludur. Kullanıcı
girdisi veya model çıktısı asla çalıştırılmaz.

## Sıfır maliyet ve güvenlik

- Yalnızca iki model kimliğine izin verilir (`DecisionClient::ALLOWED_MODELS`). Yedek model tanımlanamaz.
- Her istekten önce modelin herkese açık fiyat listesi anahtarsız sorgulanır. Fiyatların hepsi 0 değilse
  istek gönderilmez.
- İstekte `provider.allow_fallbacks: false` ve `max_price` 0 olarak gönderilir.
- İki istemci tek bir `RequestGuard` paylaşır: ortak istek bütçesi vardır ve HTTP 402 ya da `usage.cost > 0`
  görüldüğünde **iki istemci de** kilitlenir.
- Anahtar yalnızca `ENV.fetch("triz-arena")` ile okunur; hiçbir yerde yazdırılmaz veya kaydedilmez. Hata
  mesajlarında yanıt gövdesi gösterilmez.
- Otomatik yeniden deneme yoktur. 429 alınırsa benchmark durur.

## Oyun modu

Oyuncu tahminini seçmeden önce modelin isteği bir `Thread` içinde başlar. İstek yalnızca vakayı içerir,
oyuncunun seçimini içermez. Puanlama: doğru tahmin +10 puan, yanlış tahmin 5 ceza puanı; toplam puan =
10 × doğru − ceza. Rozetler:

- **İlk Doğru:** ilk doğru tahmin.
- **Seri Ustası:** art arda 3 doğru tahmin.
- **Modeli Geçen:** model yanılırken veya çekimser kalırken doğru tahmin.
- **Hiçbiri Dedektifi:** gerçek bir Hiçbiri vakasını doğru bilmek.

## Testler

**113 Minitest testi** (1114 doğrulama) internetsiz ve anahtarsız çalışır. Bunların 56'sı önceki
ödeve aittir. Testlerdeki olasılıklar açıkça işaretlenmiş **sahte** değerlerdir (`Fakes::Decider`,
`Fakes::Transport`). `TracePoint` tabanlı koruma, testlerde açılan her HTTP bağlantısını hata sayar. GitHub
Actions bu testleri Ruby 3.4 ile Ubuntu ve Windows'ta, hiçbir sır vermeden çalıştırır. Ayrıca çevrimdışı
demoyu ve veri doğrulamasını da koşar.

## Kaynaklar

- OpenRouter Decisions API: [kılavuz](https://openrouter.ai/docs/guides/features/decisions),
  [şema](https://openrouter.ai/docs/guides/features/decisions-schema),
  [API başvurusu](https://openrouter.ai/docs/api/api-reference/alphadecisions/submit-a-decisions-request)
- Modeller: [Decider Flash V1.3 (free)](https://openrouter.ai/perplexity/pplx-decider-flash-v1.3:free),
  [Decider V1.3 (free)](https://openrouter.ai/perplexity/pplx-decider-v1.3:free). Fiyatlar 10 Aralık 2026'da
  `GET /api/v1/models/{model}/endpoints` ile 0 olarak doğrulandı.
- TypeSafe Jev (kullanılmadı, yalnızca karşılaştırma için): [typesafe.ai](https://typesafe.ai/)
- TRIZ ayırma ilkeleri: [MATRIZ](https://wiki.matriz.org/docs/triz/problem-solving-tools-5890/contradictions/physical-contradiction-6056/algorithm-for-resolving-physical-contradictions/),
  [Bukhman, I. (2021), “Physical Contradictions”, Springer](https://link.springer.com/chapter/10.1007/978-981-16-1041-7_7)
- Önceki ödev (TRIZ Arena) belgeleri: [docs/TRIZ_ARENA_TR.md](docs/TRIZ_ARENA_TR.md) · Sunum metni:
  [docs/DEMO_TR.md](docs/DEMO_TR.md)

### Ders kaynakları: TRIZ ve yazılım

Dersin özgün kaynakları aşağıdadır. Üçü de 12 Aralık 2026'da açıldı ve okundu. Bağlantılar, TRIZ Journal
arşivinin metodolog.ru üzerindeki kopyasına gider.

- K. Rea, [“TRIZ and Software — 40 Principle Analogies,” Part 1](https://metodolog.ru/triz-journal/archives/2001/09/e/index.htm),
  *TRIZ Journal*, Eylül 2001. Altshuller'in ilk 20 buluş ilkesini yazılım benzetmeleriyle açıklar.
- K. Rea, [“TRIZ and Software — 40 Principle Analogies,” Part 2](https://metodolog.ru/triz-journal/archives/2001/11/e/index.htm),
  *TRIZ Journal*, Kasım 2001. Kalan 21–40. ilkeleri ele alır. Bazı fiziksel ilkeler için (ör. 29, 31,
  36–39) yazılım benzetmesi önermez.
- D. Mann, [“TRIZ for Software?”](https://www.metodolog.ru/triz-journal/archives/2004/10/04.pdf),
  *TRIZ Journal*, Ekim 2004. TRIZ'in yazılıma uygulanabilirliğini tartışır. Yaklaşık 40.000 yazılım
  patentine ve tasarım çözümüne dayanan, 21 parametreli bir yazılım çelişki matrisini ve ilkelerin
  kullanım sıklığını tanıtır.

**Çözümümüzle ilişkisi.** Bu eşleştirme sonradan kurulmuş bir benzetmedir. Makalelerde çoklu model
oylaması geçmez. Çözümün dayandığı ayırma ilkeleri (koşulda ve sistem seviyesinde ayırma) bu üç
makalede değil, yukarıdaki MATRIZ ve Bukhman kaynaklarında anlatılır.

- **Çelişkinin tanımı (Mann):** Mann'ın yazılım matrisindeki parametrelerden *Accuracy* (doğruluk)
  iyileşen parametremize karşılık gelir. *Speed* ve *Loss of Time* gecikmeye, *Amount of Data* ise
  token ve istek yüküne karşılık gelir. Mann, yazılımdaki çelişkilerin çoğunlukla yazılımın dış dünyayla
  arayüzünde ortaya çıktığını söyler. Bizim çelişkimiz de dış bir karar API'sine yapılan çağrıların
  maliyetinden doğar. Matrisin bu parametre çifti için önerdiği ilke numaraları makalede verilmez; kitapta
  yayımlanacağı belirtilir. Örnek matris çıktıları (Şekil 4–5) ise görüntü olarak basılmıştır ve metin
  olarak okunamadı. Bu nedenle matris hücresine dayanan bir iddiada bulunmuyoruz.
- **İlke 3, Yerel Kalite (Rea, Bölüm 1):** Tekdüze yapıdan tekdüze olmayana geçmek demektir. Strateji B
  her vakaya aynı işlemi uygular. Strateji C ise emin olunan vakaları tek modelle, belirsiz vakaları iki
  modelle işler. Mann'ın sıklık listesinde İlke 3, yazılımda en sık kullanılan ikinci ilkedir.
- **İlke 1, Bölme (Rea, Bölüm 1):** Rea bu ilkeyi “sistemi özerk bileşenlere bölmek” olarak yorumlar ve
  ortak bir amaca bağımsız çalışarak ulaşan ajanları örnek verir. İki modelin birbirinden bağımsız
  çağrılıp sonuçlarının birleştirilmesi bu fikre karşılık gelir.
- **İlke 23, Geri Besleme (Rea, Bölüm 2):** Rea bu ilkeyi geri başvurma ve çapraz kontrol olarak
  tanımlar. İkinci görüş, birincil kararın yalnızca gerektiğinde ikinci bir modelle çapraz kontrol
  edilmesidir.
- **İlke 24, Aracı (Rea, Bölüm 2):** Oylama katmanı, modellerin olasılık dağılımları ile nihai karar
  arasında aracı bir süreç olarak çalışır. Mann'ın sıklık listesinde İlke 24 üçüncü sıradadır.
- **İlke 15, Dinamiklik (Rea, Bölüm 1):** Sistemin özellikleri koşullara göre değişir. İkinci görüş
  sabit bir kurala göre değil, her vakadaki güven değerine göre istenir. Eşiğin kendisi ise ölçüm
  sırasında sabit tutuldu.
- **İlkelerin birleştirilmesi (Mann):** Mann, başarılı yazılım çözümlerinin çoğunun birden fazla ilkeyi
  birleştirdiğini belirtir. Bizim çözümümüz de iki ayırma ilkesini ve yukarıdaki buluş ilkelerini
  birlikte kullanır.
- **Mann'ın uyarısı:** Mann, çözülmüş yazılım problemlerinde ilkeleri sonradan *görmenin*, onları yeni
  bir problemi çözmek için *kullanmaktan* çok farklı olduğunu vurgular. Bu yüzden ölçümlerimizi ilkelerin
  kanıtı olarak sunmuyoruz. Bu veri setinde C, B'den daha az doğru çıktı (bkz.
  [Öncesi / Sonrası Ölçümleri](#öncesi--sonrası-ölçümleri)).
