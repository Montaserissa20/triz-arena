# Benchmark özeti (CANLI ölçüm)

> Bu dosya `results/benchmark.json` dosyasından otomatik üretilmiştir; elle düzenlenmemelidir.

| Alan | Değer |
| - | - |
| Durum | complete (5/5 koşu tamamlandı) |
| Durma nedeni | - |
| Başlangıç (UTC) | 2026-12-13T21:26:47Z |
| Birincil model | `perplexity/pplx-decider-flash-v1.3:free` |
| İkincil model | `perplexity/pplx-decider-v1.3:free` |
| Güven eşiği | 0.8 |
| Vaka sayısı | 30 |
| Ruby | 3.4.7 |
| HTTP çıkarım isteği | 25 |


## Koşu bazında ölçümler

| Koşu | Sıra | Strateji | Durum | D/Y/Ç | Doğruluk % | Yanıtlanan doğr. % | Kapsama % | Süre ms | ms/vaka (amortize) | İstek | Model-vaka | İkinci görüş % | Girdi token | Bildirilen ücret |
| - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |
| r1 | A>B>C | A Tek model | ok | 15/15/0 | 50.0 | 50.0 | 100.0 | 320.0 | 10.7 | 1 | 30 | 0.0 | 3821 | 0 |
| r1 | A>B>C | B Tam çoklu oylama | ok | 20/9/1 | 66.7 | 69.0 | 96.7 | 750.7 | 25.0 | 2 | 60 | 100.0 | 7642 | 0 |
| r1 | A>B>C | C Uyarlanabilir oylama | ok | 17/12/1 | 56.7 | 58.6 | 96.7 | 1250.5 | 41.7 | 2 | 40 | 33.3 | 5171 | 0 |
| r2 | B>C>A | B Tam çoklu oylama | ok | 20/9/1 | 66.7 | 69.0 | 96.7 | 781.7 | 26.1 | 2 | 60 | 100.0 | 7642 | 0 |
| r2 | B>C>A | C Uyarlanabilir oylama | ok | 17/12/1 | 56.7 | 58.6 | 96.7 | 690.4 | 23.0 | 2 | 40 | 33.3 | 5171 | 0 |
| r2 | B>C>A | A Tek model | ok | 15/15/0 | 50.0 | 50.0 | 100.0 | 378.5 | 12.6 | 1 | 30 | 0.0 | 3821 | 0 |
| r3 | C>A>B | C Uyarlanabilir oylama | ok | 17/12/1 | 56.7 | 58.6 | 96.7 | 685.4 | 22.8 | 2 | 40 | 33.3 | 5171 | 0 |
| r3 | C>A>B | A Tek model | ok | 15/15/0 | 50.0 | 50.0 | 100.0 | 325.1 | 10.8 | 1 | 30 | 0.0 | 3821 | 0 |
| r3 | C>A>B | B Tam çoklu oylama | ok | 20/9/1 | 66.7 | 69.0 | 96.7 | 813.6 | 27.1 | 2 | 60 | 100.0 | 7642 | 0 |
| r4 | A>B>C | A Tek model | ok | 15/15/0 | 50.0 | 50.0 | 100.0 | 364.8 | 12.2 | 1 | 30 | 0.0 | 3821 | 0 |
| r4 | A>B>C | B Tam çoklu oylama | ok | 20/9/1 | 66.7 | 69.0 | 96.7 | 854.1 | 28.5 | 2 | 60 | 100.0 | 7642 | 0 |
| r4 | A>B>C | C Uyarlanabilir oylama | ok | 17/12/1 | 56.7 | 58.6 | 96.7 | 842.2 | 28.1 | 2 | 40 | 33.3 | 5171 | 0 |
| r5 | B>C>A | B Tam çoklu oylama | ok | 20/9/1 | 66.7 | 69.0 | 96.7 | 1142.8 | 38.1 | 2 | 60 | 100.0 | 7642 | 0 |
| r5 | B>C>A | C Uyarlanabilir oylama | ok | 17/12/1 | 56.7 | 58.6 | 96.7 | 614.7 | 20.5 | 2 | 40 | 33.3 | 5171 | 0 |
| r5 | B>C>A | A Tek model | ok | 15/15/0 | 50.0 | 50.0 | 100.0 | 301.4 | 10.0 | 1 | 30 | 0.0 | 3821 | 0 |

## Ortalama ± standart sapma (tamamlanan koşular)

| Strateji | Koşu | Doğruluk % | Yanıtlanan doğr. % | Kapsama % | Süre ms | ms/vaka | İstek | Model-vaka | İkinci görüş % | Girdi token |
| - | - | - | - | - | - | - | - | - | - | - |
| A Tek model | 5 | 50.0 ± 0.0 | 50.0 ± 0.0 | 100.0 ± 0.0 | 338.0 ± 32.4 | 11.3 ± 1.1 | 1.0 ± 0.0 | 30.0 ± 0.0 | 0.0 ± 0.0 | 3821 ± 0 |
| B Tam çoklu oylama | 5 | 66.7 ± 0.0 | 69.0 ± 0.0 | 96.7 ± 0.0 | 868.6 ± 158.0 | 29.0 ± 5.3 | 2.0 ± 0.0 | 60.0 ± 0.0 | 100.0 ± 0.0 | 7642 ± 0 |
| C Uyarlanabilir oylama | 5 | 56.7 ± 0.0 | 58.6 ± 0.0 | 96.7 ± 0.0 | 816.6 ± 256.3 | 27.2 ± 8.6 | 2.0 ± 0.0 | 40.0 ± 0.0 | 33.3 ± 0.0 | 5171 ± 0 |

## Karşılaştırmalar (ikinci strateji − birinci)

Doğruluk farkı yüzde puandır (koşu bazında eşleştirilmiş fark, ortalama ± s.s.). Diğer sütunlar ortalamalara göre yüzde değişimdir; negatif değer azalma demektir.

| Karşılaştırma | Doğruluk farkı (yp) | Kapsama farkı (yp) | Süre değişimi % | İstek değişimi % | Model-vaka değişimi % | Girdi token değişimi % |
| - | - | - | - | - | - | - |
| A → B | 16.7 ± 0.0 | -3.3 ± 0.0 | 157.0 | 100.0 | 100.0 | 100.0 |
| B → C | -10.0 ± 0.0 | 0.0 ± 0.0 | -6.0 | 0.0 | -33.3 | -32.3 |
| A → C | 6.7 ± 0.0 | -3.3 ± 0.0 | 141.6 | 100.0 | 33.3 | 35.3 |

## Maliyet

| Strateji | Bildirilen toplam ücret (kredi) | Ücret alanı her yanıtta var mı | SİMÜLE maliyet / koşu (USD) |
| - | - | - | - |
| A | 0.0 | evet | 0.00003821 |
| B | 0.0 | evet | 0.00011463 |
| C | 0.0 | evet | 0.00006521 |

SİMÜLE maliyet gerçek bir ücret değildir: girdi token sayısı, ücretli V1.2 kardeş modellerin liste fiyatlarıyla (flash 0,01 $/1M, standart 0,02 $/1M; 2026-12-10) çarpılmıştır. Bildirilen ücret 0 ise gerçek dolar tasarrufu iddia edilmez.

## Vaka bazında doğru sayısı (5 koşu)

| Vaka | İş yükü | Altın | A doğru | B doğru | C doğru | C ikinci görüş |
| - | - | - | - | - | - | - |
| c01 | W1 | c | 5 | 5 | 5 | 0 |
| c02 | W1 | b | 5 | 5 | 5 | 5 |
| c03 | W1 | a | 0 | 0 | 0 | 5 |
| c04 | W1 | d | 5 | 5 | 5 | 5 |
| c05 | W1 | b | 0 | 5 | 0 | 0 |
| c06 | W1 | hicbiri | 0 | 0 | 0 | 5 |
| c07 | W2 | c | 0 | 0 | 0 | 5 |
| c08 | W2 | a | 5 | 5 | 5 | 0 |
| c09 | W2 | c | 5 | 5 | 5 | 0 |
| c10 | W2 | b | 0 | 0 | 0 | 5 |
| c11 | W2 | d | 0 | 5 | 0 | 0 |
| c12 | W2 | hicbiri | 0 | 0 | 0 | 0 |
| c13 | W3 | b | 0 | 5 | 5 | 5 |
| c14 | W3 | c | 5 | 5 | 5 | 0 |
| c15 | W3 | a | 5 | 5 | 5 | 0 |
| c16 | W3 | d | 0 | 0 | 0 | 0 |
| c17 | W3 | b | 5 | 5 | 5 | 0 |
| c18 | W3 | hicbiri | 0 | 0 | 0 | 5 |
| c19 | W4 | b | 5 | 5 | 5 | 0 |
| c20 | W4 | a | 5 | 5 | 5 | 0 |
| c21 | W4 | d | 0 | 0 | 0 | 0 |
| c22 | W4 | c | 0 | 0 | 0 | 5 |
| c23 | W4 | b | 5 | 5 | 5 | 0 |
| c24 | W4 | hicbiri | 0 | 0 | 0 | 0 |
| c25 | W5 | c | 0 | 5 | 5 | 5 |
| c26 | W5 | a | 5 | 5 | 5 | 0 |
| c27 | W5 | d | 5 | 5 | 5 | 0 |
| c28 | W5 | c | 5 | 5 | 5 | 0 |
| c29 | W5 | b | 0 | 5 | 0 | 0 |
| c30 | W5 | hicbiri | 5 | 5 | 5 | 0 |

İş yükü bazında doğruluk: W1/A: 50.0%, W1/B: 66.7%, W1/C: 50.0%, W2/A: 33.3%, W2/B: 50.0%, W2/C: 33.3%, W3/A: 50.0%, W3/B: 66.7%, W3/C: 66.7%, W4/A: 50.0%, W4/B: 50.0%, W4/C: 50.0%, W5/A: 66.7%, W5/B: 100.0%, W5/C: 83.3%

Tanımlar: doğruluk = doğru / toplam; yanıtlanan doğruluk = doğru / (doğru + yanlış); kapsama = (doğru + yanlış) / toplam. Çekimser: karar yok veya yanıtlanabilir vakada Hiçbiri. Süre: stratejinin CLOCK_MONOTONIC ile ölçülen gerçek duvar saati süresi; vaka başı değer amortize edilmiştir.
