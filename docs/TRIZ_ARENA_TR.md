# TRIZ Arena — Yazılım Mühendisliği için Yenilik Algoritması

> **Önceki ödev.** Bu belge ilk ödevin (TRIZ Arena, `ruby yenilik.rb`) özgün README'sidir ve
> değiştirilmeden korunmuştur. Vaka 23 uzantısı için depo kökündeki [README.md](../README.md)
> dosyasına bakın. Aşağıdaki komutlar depo kökünden çalıştırılır.

Oyuncunun mühendislik kararlarını bir **karar modelinin** (decision model) kararlarıyla
karşılaştıran, TRIZ temelli, oyunlaştırılmış bir Ruby komut satırı uygulaması.

> **Ödev konsepti:** Bu projenin fikri, dersin öğretim üyesinin **30 Kasım 2026** tarihli
> dersine aittir. Uygulama o derste verilen ödevi gerçekler.

## Amaç

1. Doğal dille yazılmış bir yazılım problemini TRIZ adımlarıyla çözmek.
2. Her adımda insan ve model kararını **birbirinden bağımsız** almak.
3. Karar modelinin gerçek olasılık dağılımını ve gerçek gecikmesini göstermek.
4. Belirsizlikte **fail-closed** davranmak: emin değilsek karar vermemek.

## System 1 ve System 2

Kavramlar Daniel Kahneman'ın hızlı/yavaş düşünme ayrımından ödünç alınmıştır.

| | System 1 (bu projede) | System 2 (karşılaştırma) |
| - | - | - |
| Örnek | Karar modeli | Üretken LLM ile akıl yürütme |
| Çıktı | Tanımlı adaylar üzerinde olasılık dağılımı | Serbest metin |
| Gecikme | Aşağıdaki gerçek ölçümler | 5–11 sn (**sınıf referansı**, bu projede ölçülmedi) |
| Zayıf yön | Gerekçe üretmez, adaylarla sınırlıdır | Yavaş ve pahalı olabilir |

Bu bir benzetmedir; modelin insan bilişi gibi çalıştığı iddia edilmez.

## TRIZ metodolojisi

TRIZ, Genrich Altshuller ve çalışma arkadaşlarının patent analizlerinden geliştirdiği
yenilikçi problem çözme yöntemidir. Temel fikir **teknik çelişki**dir: bir özelliği
iyileştirirken başka bir özellik kötüleşir. Klasik TRIZ bu çelişkiler için 39 mühendislik
parametresi, 40 buluş ilkesi ve 39×39'luk bir çelişki matrisi kullanır.

### Klasik ilkeler ve yazılım uyarlamaları

| Bu projedeki ad | Tür | Klasik no |
| - | - | - |
| Bölümleme (Segmentation) | Klasik ilke | 1 |
| Ön eylem (Preliminary action) | Klasik ilke | 10 |
| Dinamiklik (Dynamics) | Klasik ilke | 15 |
| Geri bildirim (Feedback) | Klasik ilke | 23 |
| Aracı (Intermediary) | Klasik ilke | 24 |
| Paralel işleme | Yazılım uyarlaması | — |
| Sınırlı önbellekleme | Yazılım uyarlaması | — |
| Aşamalı doğrulama | Yazılım uyarlaması | — |
| Soyutlama | Yazılım uyarlaması | — |
| Asenkron kuyruk | Yazılım uyarlaması | — |
| Riske dayalı kod incelemesi | Yazılım uyarlaması | — |

Klasik ilkelerin yazılıma uygulanış biçimi de bizim yorumumuzdur.

### Çelişki matrisi

> `lib/triz_matrix.rb` içindeki matris **Altshuller'in orijinal 39×39 matrisi değildir.**
> Ders projesi için hazırlanmış, doğrulanmamış, özel bir yazılım uyarlamasıdır.

Her hücre üç çözüm adayı ve “Diğer / hiçbiri” seçeneğini içerir (toplam 20 hücre):

| İyileşen | Kötüleşebilecek | Çözüm adayları |
| - | - | - |
| Performans | Bellek | Sınırlı önbellek, Bölümleme, Ön eylem |
| Performans | Karmaşıklık | Soyutlama, Bölümleme, Geri bildirim |
| Performans | Güncellik | Sınırlı önbellek, Dinamiklik, Asenkron kuyruk |
| Performans | Güvenilirlik | Paralel işleme, Aşamalı doğrulama, Asenkron kuyruk |
| Kaynak tüketimi | Hız | Sınırlı önbellek, Bölümleme, Dinamiklik |
| Kaynak tüketimi | Karmaşıklık | Soyutlama, Geri bildirim, Bölümleme |
| Kaynak tüketimi | Güvenilirlik | Geri bildirim, Asenkron kuyruk, Aşamalı doğrulama |
| Kaynak tüketimi | Teslim hızı | Geri bildirim, Ön eylem, Aracı |
| Güvenlik | Kullanıcı deneyimi | Dinamiklik, Ön eylem, Aracı |
| Güvenlik | Hız | Sınırlı önbellek, Asenkron kuyruk, Paralel işleme |
| Güvenlik | Teslim hızı | Riske dayalı inceleme, Aşamalı doğrulama, Ön eylem |
| Güvenlik | Karmaşıklık | Soyutlama, Aracı, Bölümleme |
| Bakım yapılabilirlik | Dış bağımlılıklar | Soyutlama, Aracı, Bölümleme |
| Bakım yapılabilirlik | Hız | Soyutlama, Sınırlı önbellek, Geri bildirim |
| Bakım yapılabilirlik | Teslim/inceleme hızı | Riske dayalı inceleme, Aşamalı doğrulama, Bölümleme |
| Bakım yapılabilirlik | Güvenilirlik | Aşamalı doğrulama, Aracı, Geri bildirim |
| Güvenilirlik | Hız | Asenkron kuyruk, Paralel işleme, Dinamiklik |
| Güvenilirlik | Bellek | Bölümleme, Sınırlı önbellek, Dinamiklik |
| Güvenilirlik | Teslim/inceleme hızı | Riske dayalı inceleme, Aşamalı doğrulama, Geri bildirim |
| Güvenilirlik | Karmaşıklık | Aracı, Soyutlama, Ön eylem |

Matriste olmayan bir çift için boş küme döner ve uygulama karar vermekten kaçınır.

### Kaynaklar

- Altshuller, G. (1999). *The Innovation Algorithm*. Technical Innovation Center.
- [TRIZ — Wikipedia](https://en.wikipedia.org/wiki/TRIZ)
- [40 inventive principles — Wikipedia](https://en.wikipedia.org/wiki/40_principles_of_invention)
- [TRIZ Technical Contradictions Matrix — Minitab](https://support.minitab.com/en-us/workspace/help-and-how-to/forms/types-of-forms/product-development/triz-technical-contradictions-matrix/)
- [TRIZ tanıtımı — WIPO TISC](https://www.wipo.int/export/sites/www/tisc/en/docs/tisc-toolkit-triz-description.pdf)
- [Bukhman, I. (2021), “Software Contradictions” — Springer](https://link.springer.com/chapter/10.1007/978-981-16-1041-7_8) (yazılıma özel bir yaklaşım; bu projenin matrisi ondan alınmamıştır)

## Mimari ve iş akışı

```
yenilik.rb
 └─ lib/game.rb ─┬─ lib/triz_matrix.rb      deterministik aday üretimi
                 ├─ lib/decision_client.rb  Decisions API (ağ erişimi yalnızca burada)
                 │    └─ lib/decision_result.rb
                 ├─ lib/scoring.rb          fail-closed politika ve puan
                 └─ lib/report.rb           terminal raporu
```

1. **Niyet:** Oyuncu problemi yazar (5–500 karakter) veya hazır örnek seçer.
2. **Mühendislik sorunu:** 5 kategori + Diğer/hiçbiri.
3. **Çelişki:** Seçilen soruna göre kötüleşebilecek özellik + Diğer/hiçbiri.
4. **TRIZ çözümü:** Matris hücresinden gelen adaylar + Diğer/hiçbiri.
5. **Rapor:** Olasılıklar, seçimler, cezalar, puan, seviye, gecikmeler.

Her aşamada API isteği, oyuncuya soru sorulmadan **önce** arka plan `Thread`'inde başlar.
Bu yüzden oyuncunun o anki seçimi isteğe giremez. Model sonucu yalnızca final raporunda
gösterilir. Sonraki aşamalara bağlam olarak oyuncunun **önceki** seçimleri gönderilir.

İstek gövdesi (özet):

```json
{
  "model": "perplexity/pplx-decider-v1.3:free",
  "state": { "problem_statement": "..." },
  "questions": { "decision": { "type": "choice", "instructions": "...", "criteria": { "id": "açıklama" } } },
  "provider": { "allow_fallbacks": false, "max_price": { "prompt": "0", "completion": "0" } }
}
```

Yanıttan `answers.decision.choice` ve `answers.decision.probabilities` okunur
([Decisions API](https://openrouter.ai/docs/guides/features/decisions),
[şema](https://openrouter.ai/docs/guides/features/decisions-schema)). Uç nokta “alpha”
durumundadır; şema değişebilir.

## Kurulum (Ruby 3.4)

Yalnızca Ruby 3.4 gerekir; ek gem kurulmaz (Minitest Ruby ile gelir).

### Windows PowerShell

[RubyInstaller](https://rubyinstaller.org/) ile Ruby 3.4 kurun, sonra:

```powershell
ruby -v
```

Anahtarı ekranda göstermeden kullanıcı ortam değişkeni olarak kaydedin:

```powershell
$s = Read-Host "OpenRouter anahtari" -AsSecureString
[Environment]::SetEnvironmentVariable("triz-arena", [System.Net.NetworkCredential]::new("", $s).Password, "User")
```

Ardından yeni bir terminal açın. Değeri **yazdırmadan** varlığını kontrol edin:

```powershell
Test-Path 'Env:triz-arena'
```

### Linux / Bash

Ruby 3.4'ü dağıtım paketiniz, `rbenv` veya `ruby-install` ile kurun. `triz-arena` adında
tire olduğu için Bash'te `export triz-arena=...` **çalışmaz**; `env` kullanın:

```bash
read -rs -p "OpenRouter anahtari: " KEY; echo
env "triz-arena=$KEY" ruby yenilik.rb
unset KEY
```

Değeri yazdırmadan kontrol (değişkenin tanımlandığı ortamda):

```bash
printenv triz-arena >/dev/null && echo "tanimli" || echo "tanimli degil"
```

## Çalıştırma

```powershell
ruby yenilik.rb
```

Renksiz (düz metin) çıktı için:

```powershell
ruby yenilik.rb --plain
```

Menüden kendi senaryonuzu veya 5 hazır örnekten birini seçebilir, art arda tur
oynayabilir, toplam istatistikleri görebilirsiniz. Her istemde `q` ile çıkılır.
Yazdığınız metin OpenRouter/Perplexity'ye gönderilir: gizli veya kişisel bilgi yazmayın.

## Testler

Testler internet ve API anahtarı gerektirmez:

```powershell
ruby -w -e "Dir.glob('test/test_*.rb').sort.each { |f| require File.expand_path(f) }"
```

Testlerdeki tüm yanıtlar açıkça **sahtedir** (`Fakes` modülü). `TracePoint` tabanlı bir
koruma, test sırasında herhangi bir HTTP bağlantısı açılırsa testi düşürür. GitHub
Actions aynı komutu Ruby 3.4 ile Ubuntu ve Windows üzerinde, hiçbir sır tanımlamadan çalıştırır.

## Puanlama formülü

Her aşama *i* için:

```
ceza_i = (en_yüksek_model_olasılığı_i − oyuncunun_seçiminin_olasılığı_i) × 100
puan   = yuvarla(100 − (ceza_1 + ceza_2 + ceza_3) / 3)
```

Puan 0–100 arasındadır ve yalnızca üç aşama da geçerliyse hesaplanır.

| Aşama | Model en yüksek | Oyuncunun seçimi | Ceza |
| - | - | - | - |
| 1 | 0,80 | 0,80 | 0 |
| 2 | 0,60 | 0,30 | 30 |
| 3 | 0,50 | 0,30 | 20 |

Puan = yuvarla(100 − 50/3) = **83**.

| Puan | Seviye |
| - | - |
| 90–100 | TRIZ Ustası |
| 75–89 | Yenilikçi Mühendis |
| 50–74 | Problem Çözücü |
| 0–49 | TRIZ Çırağı |

**Puan modelle uyumu ölçer; mühendislik açısından nesnel doğruluğu ölçmez.**

## Fail-closed davranışı

| Durum | Sonuç |
| - | - |
| Oyuncu “Diğer / hiçbiri” seçer | Tur durur, matris araması yapılmaz |
| Model “Diğer / hiçbiri” seçer | Tur durur |
| En yüksek olasılık < 0,40 | “Belirsiz”, tur durur |
| İlk sırada eşitlik | “Belirsiz”, tur durur |
| Anahtar yok, zaman aşımı, bağlantı/HTTP hatası, 429, model yok | Hata gösterilir, olasılık üretilmez |
| Geçersiz JSON, geçersiz olasılık, bilinmeyen aday, farklı model | Yanıt reddedilir |
| Desteklenmeyen çelişki | Karar verilmez |

Tamamlanamayan turda **puan ve ceza yoktur**; başarılı sayılmaz. Oyuncu isterse turu elle
tekrarlar veya senaryoyu düzenler. Otomatik tekrar ve model değiştirme yoktur.
0,40 eşiği bir **uygulama politikasıdır**; bilimsel olarak kalibre edilmiş bir eşik
değildir. Eşik, API'nin ayrı `confidence` alanına değil, en yüksek aday olasılığına uygulanır.

### Sıfır maliyet güvenceleri

- Yalnızca `perplexity/pplx-decider-v1.3:free` kabul edilir; yedek model tanımlanamaz.
- İstekten önce herkese açık fiyat listesi (anahtarsız) kontrol edilir; tüm fiyatlar 0 değilse istek gönderilmez.
- İstekte sağlayıcı yedeklemesi kapalı ve azami fiyat 0'dır.
- HTTP 402 veya `usage.cost > 0` görülürse istemci kilitlenir.

Bunlar uygulama tarafı korumalardır; faturalandırmanın nihai kaynağı OpenRouter hesabınızdır.

## Fortune 500 araştırması: Workday ve TypeSafe Jev

> **Önemli ayrım:** Ödevin araştırma bölümü **TypeSafe Jev**'i konu alır. Uygulamanın
> kodu ise Jev'i değil, **Perplexity Decider V1.3**'ü kullanır.

Erişim tarihi: 5 Aralık 2026.

### Kaynaklarda doğrulanan bilgiler

- **Fortune 500 üyeliği:** Workday, Fortune'un 2026 Fortune 500 listesinde **430.** sıradadır.
  Sayfada güncelleme tarihi 3 Haziran 2026, 31 Ocak 2026'da biten mali yıl geliri
  9.552 milyon $ olarak görünür. [1]
- **Uygulama:** Workday, 13 Ekim 2026'da Sana'yı yeni “Workday Home” olarak duyurdu.
  Basın bülteni, uyarlanabilir arayüzün TypeSafe AI'ın Jev modeliyle çalıştığını ve
  form, takvim, onay kartı gibi öğelerin anlık oluşturulduğunu belirtir. [2]
- **İş problemi:** The New Stack'e göre Sana ekranı kullanıcı yazarken oluşturur; bir LLM'in
  arayüz çizmesi yerine Jev, Workday'in tasarım sistemindeki hazır bileşenler arasından
  seçim yapar. Örneğin izin talebinde tarih seçici gösterilmiştir. [3]
- **Neden karar modeli:** Aynı haberde Workday'in yapay zekâ direktörü Joel Hellermark,
  arayüzün tamamını üreten yaklaşımın yavaş olduğunu, bileşen seçen bir sınıflandırma
  modelinin ise neredeyse anında çalıştığını anlatır. [3]
- Habere göre Workday, TypeSafe'i doğal dil işleme, niyet sınıflandırma ve güven puanlama
  için alt veri işleyen listesine eklemiştir. Workday tasarım sisteminin boyutunu ve uygun
  bileşen bulunmadığında ne olduğunu açıklamamıştır. [3]

### Mühendislik yorumumuz (kaynak iddiası değildir)

- Arayüz seçimi **kapalı kümeli** bir karardır: adaylar önceden tasarlanmış bileşenlerdir.
  Karar modeli kümede olmayan bir bileşen “uyduramaz”; üretken LLM çıktısı ise ayrıştırma
  ve doğrulama gerektirir.
- Etkileşimli arayüzde gecikme doğrudan kullanıcı deneyimidir; tek geçişli karar burada avantajlıdır.
- Aday olasılıkları, belirsiz durumda geri düşme (fail-closed) politikası kurmayı kolaylaştırır.
- Bu, TRIZ Arena'daki yaklaşımla aynı kalıptır: önceden tanımlı adaylar + olasılık + eşik.

Üretici iddiaları (ör. Jev gecikme ve maliyet rakamları) bu projede doğrulanmamıştır.

**Kaynaklar**

1. Fortune, “Workday” şirket profili: <https://fortune.com/company/workday/>
2. Workday Newsroom (13 Ekim 2026): <https://newsroom.workday.com/2026-10-13-Sana-Is-the-New-Workday-Home-A-Dynamic-Agentic-Experience-Built-to-Finish-the-Work%2C-Not-Just-Answer-Questions>
3. Frederic Lardinois, The New Stack (13 Ekim 2026): <https://thenewstack.io/workday-is-using-typesafes-jev-to-build-user-interfaces-on-the-fly/>

## Uygulamada neden Perplexity Decider V1.3?

- Ödev kapsamında öğretim üyesi alternatif bir Decision API kullanımına izin vermektedir.
- [`perplexity/pplx-decider-v1.3:free`](https://openrouter.ai/perplexity/pplx-decider-v1.3:free)
  gerçek bir karar modelidir ve kontrol tarihinde fiyatı 0'dır. Aynı listede
  `typesafe/jev-1.14` ücretlidir; bu projede ücretli API kullanımı yasaktır.
- `choice` ilkeli, adaylar üzerinde gerçek bir olasılık dağılımı döndürür.

## Örnek terminal raporu (gerçek çalıştırmadan kısaltılmış)

5 Aralık 2026, hazır senaryo “Uygulamam çok yavaş.” (oyuncu her aşamada 1. adayı seçti):

```
=== AŞAMA 3: Teknik çelişki ===
Oyuncu seçimi : Bellek ve kaynak tüketimi artar
+---------------------------------------+----------+----------------------+--------------+
| Aday                                  | Olasılık | Dağılım              | Seçen        |
+---------------------------------------+----------+----------------------+--------------+
| Bellek ve kaynak tüketimi artar       |  46.4%   | #########            | oyuncu+model |
| Kod ve mimari karmaşıklığı artar      |  40.2%   | ########             |              |
| Hata riski artar, güvenilirlik düşer  |   9.4%   | ##                   |              |
| Veri tutarlılığı / güncelliği bozulur |   3.0%   | #                    |              |
| Diğer / hiçbiri                       |   1.1%   |                      |              |
+---------------------------------------+----------+----------------------+--------------+
En yüksek olasılık : Bellek ve kaynak tüketimi artar (46.4%)
İkinci olasılık : Kod ve mimari karmaşıklığı artar (40.2%)
Gecikme : 330.2 ms
Durum : Kabul edildi
Ceza puanı : 0.0

=== SONUÇ ===
Toplam puan : 100/100
Seviye : TRIZ Ustası
```

## Gerçek ölçüm sonuçları

Tek bir canlı duman testi; Windows 11, Ruby 3.4.7, 5 Aralık 2026. Sunan model:
`perplexity/pplx-decider-v1.3-20261112`, sağlayıcı Perplexity, her yanıtta `usage.cost = 0`.

| Karar | Seçim | En yüksek olasılık | Gecikme |
| - | - | - | - |
| Mühendislik sorunu | Performans ve hız | %99,1 | 560,0 ms |
| Çelişki | Bellek tüketimi | %46,4 | 330,2 ms |
| TRIZ çözümü | Sınırlı önbellekleme | %91,1 | 365,9 ms |
| **Ortalama** | | | **418,7 ms** |

Gecikme; bağlantı kurulumu dahil, istek gönderiminden yanıt gövdesinin alınmasına kadar
`Process.clock_gettime(Process::CLOCK_MONOTONIC)` ile ölçülür (fiyat kontrolü hariç).
Üç ölçüm istatistiksel bir kıyaslama değildir. **100–250 ms garanti edilmez**; bu testte
tüm ölçümler 250 ms'nin üzerindeydi.

### Sınıf referansıyla hız karşılaştırması

Öğretim üyesinin sınıfta verdiği üretken LLM aralığı **5–11 sn**'dir (bu projede
ölçülmedi, ücretli model çağrılmadı). 418,7 ms ortalamaya göre oran yaklaşık
**11,9× – 26,3×**.

## Ücretsiz API sınırlamaları

- Ücretsiz model hız/kota sınırına takılabilir (HTTP 429); kesin sınırlar model sayfasında belirtilmemiştir.
- Ücretsiz uç nokta haber verilmeden kaldırılabilir veya ücretli olabilir; bu durumda uygulama istek göndermez.
- Erişilebilirlik ve gecikme garantisi yoktur. Veri işleme koşulları için sağlayıcı politikalarına bakın.
- Bir tam tur en fazla 3 çıkarım isteği yapar.

## Sorun giderme

| Mesaj / belirti | Çözüm |
| - | - |
| `'triz-arena' ortam değişkeni tanımlı değil` | Değişkeni tanımlayın ve yeni terminal açın |
| HTTP 401 | Anahtarın geçerli olduğunu OpenRouter panelinden kontrol edin |
| HTTP 403 | Anahtar sınırı veya erişim engeli; faturalandırmayı bu uygulama için artırmayın |
| HTTP 429 | Bekleyip turu elle tekrarlayın |
| HTTP 404 / “Sıfır maliyet doğrulanamadı” | Ücretsiz model şu an kullanılamıyor; başka modele geçmeyin |
| `OpenSSL::SSL::SSLError` | Ruby/OpenSSL sertifikalarını güncelleyin; doğrulamayı kapatmayın |
| Türkçe karakterler bozuk | Windows Terminal kullanın veya `chcp 65001` deneyin |
| “güven eşiğin altında” | Senaryoyu daha ayrıntılı yazın |

## Proje sınırlamaları

- Matris küçük, elle hazırlanmış ve deneysel olarak doğrulanmamıştır.
- Puan model uyumudur; model yanlış veya yanlı olabilir (ör. aday sırasından etkilenme).
- Adaylar Türkçe, model talimatları İngilizcedir; Türkçe performansı ayrıca ölçülmedi.
- Kullanıcı metnindeki yönlendirme girişimlerine karşı yalnızca talimat düzeyinde önlem vardır.
- İstatistikler yalnızca oturum süresince tutulur.
- Decisions API “alpha” sürümündedir.

## CLAUDE.md hakkında

`CLAUDE.md`, Git'te `AGENTS.md`'yi gösteren bir sembolik bağlantıdır (mod `120000`).
Windows'ta sembolik bağlantı izni yoksa (`core.symlinks=false`) çalışma kopyasında içeriği
yalnızca `AGENTS.md` yazan küçük bir dosya görünür; bu Git'in standart temsilidir, kopya
değildir. Linux'ta veya Geliştirici Modu açık Windows'ta gerçek bağlantı olarak çıkar.

```powershell
git ls-files -s CLAUDE.md
```
