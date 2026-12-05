# frozen_string_literal: true

# Deterministic software-engineering contradiction matrix.
#
# This is a custom, course-project adaptation. It is NOT Altshuller's original
# 39x39 matrix: the parameters, cells and software techniques are our own.
module TrizMatrix
  OTHER = "other"
  OTHER_LABEL = "Diğer / hiçbiri"

  # kind :classic => one of Altshuller's 40 principles (number given);
  # kind :software => a software-engineering technique inspired by TRIZ.
  Principle = Data.define(:id, :name, :kind, :number) do
    def tag = kind == :classic ? "TRIZ ##{number}" : "yazılım uyarlaması"
  end

  PRINCIPLES = [
    ["segmentation", "Bölümleme", :classic, 1],
    ["preliminary_action", "Ön eylem", :classic, 10],
    ["dynamics", "Dinamiklik", :classic, 15],
    ["feedback", "Geri bildirim", :classic, 23],
    ["intermediary", "Aracı", :classic, 24],
    ["parallel_processing", "Paralel işleme", :software, nil],
    ["bounded_caching", "Sınırlı önbellekleme", :software, nil],
    ["progressive_validation", "Aşamalı doğrulama", :software, nil],
    ["abstraction", "Soyutlama", :software, nil],
    ["async_queue", "Asenkron kuyruk", :software, nil],
    ["risk_based_review", "Riske dayalı kod incelemesi", :software, nil]
  ].to_h { |id, name, kind, number| [id, Principle.new(id: id, name: name, kind: kind, number: number)] }.freeze

  # Engineering problem = the characteristic the player wants to improve.
  PROBLEMS = {
    "performance" => "Performans ve hız",
    "resources" => "Kaynak tüketimi (bellek, CPU, maliyet)",
    "security" => "Güvenlik",
    "maintainability" => "Bakım yapılabilirlik",
    "reliability" => "Güvenilirlik"
  }.freeze

  # Characteristics that could get worse.
  CHARACTERISTICS = {
    "memory" => "Bellek ve kaynak tüketimi artar",
    "complexity" => "Kod ve mimari karmaşıklığı artar",
    "freshness" => "Veri tutarlılığı / güncelliği bozulur",
    "speed" => "Yanıt süresi ve hız kötüleşir",
    "usability" => "Kullanıcı deneyimi kötüleşir",
    "delivery" => "Geliştirme, inceleme ve teslim hızı düşer",
    "dependencies" => "Dış bağımlılıklar artar",
    "reliability" => "Hata riski artar, güvenilirlik düşer"
  }.freeze

  CELLS = {
    "performance" => {
      "memory" => {
        "bounded_caching" => "Boyut ve süre sınırı olan (LRU/TTL) önbellek kullan",
        "segmentation" => "Büyük işleri ve veriyi sayfalayarak küçük parçalarda işle",
        "preliminary_action" => "Sık gereken küçük sonuçları ve indeksleri önceden hazırla"
      },
      "complexity" => {
        "abstraction" => "Hızlandırma ayrıntılarını sade bir arayüzün arkasına gizle",
        "segmentation" => "Yalnızca ölçülen darboğazı ayrı bir modüle ayırıp optimize et",
        "feedback" => "Profil ölçümleriyle yalnızca kanıtlanan sıcak noktaları düzelt"
      },
      "freshness" => {
        "bounded_caching" => "Kısa ömürlü ve olayla geçersiz kılınan önbellek kullan",
        "dynamics" => "Verinin değişim sıklığına göre önbellek süresini uyarla",
        "async_queue" => "Türetilmiş verileri olay kuyruğuyla arka planda güncelle"
      },
      "reliability" => {
        "parallel_processing" => "Bağımsız işleri sınırlı bir iş parçacığı havuzunda paralel yürüt",
        "progressive_validation" => "Optimizasyonu özellik bayrağı ve kademeli yayınla doğrula",
        "async_queue" => "Yavaş işleri tekrar denenebilir bir kuyruğa taşı"
      }
    },
    "resources" => {
      "speed" => {
        "bounded_caching" => "Yalnızca en sık kullanılan verileri sabit boyutlu önbellekte tut",
        "segmentation" => "Veriyi akış halinde, sabit boyutlu parçalarla işle",
        "dynamics" => "Havuz ve tampon boyutlarını yüke göre ayarla"
      },
      "complexity" => {
        "abstraction" => "Kaynak açma-kapama işini ortak bir bileşende topla",
        "feedback" => "Bellek profili ve sınır alarmlarıyla en büyük tüketiciyi hedefle",
        "segmentation" => "Ağır özellikleri ayrı ve gerektiğinde yüklenen modüllere böl"
      },
      "reliability" => {
        "feedback" => "Tüketimi izle; eşik aşılınca geri basınç uygula",
        "async_queue" => "Ani yükü sınırlı bir kuyrukla düzleştir",
        "progressive_validation" => "Kaynak limitlerini yük testiyle kademeli olarak sıkılaştır"
      },
      "delivery" => {
        "feedback" => "Sürekli entegrasyona bellek ve süre bütçesi kontrolü ekle",
        "preliminary_action" => "Kaynak bütçesini ve güvenli varsayılanları baştan belirle",
        "intermediary" => "Ağır kaynak yönetimini hazır bir vekil veya yönetilen servise bırak"
      }
    },
    "security" => {
      "usability" => {
        "dynamics" => "Risk düzeyine göre uyarlanan (adaptif) kimlik doğrulama uygula",
        "preliminary_action" => "Güvenli varsayılanları ve cihaz kaydını önceden hazırla",
        "intermediary" => "Tek oturum açma veya geçiş anahtarı sağlayıcısını aracı yap"
      },
      "speed" => {
        "bounded_caching" => "Doğrulanmış yetki kararlarını kısa süreli ve sınırlı önbellekle",
        "async_queue" => "Engelleyici olmayan denetim ve taramaları arka plan kuyruğuna al",
        "parallel_processing" => "Birbirinden bağımsız güvenlik kontrollerini paralel çalıştır"
      },
      "delivery" => {
        "risk_based_review" => "Güvenlik açısından kritik değişikliklere derin inceleme uygula",
        "progressive_validation" => "Hızlı taramaları her commit'te, ağır testleri sonraki aşamada çalıştır",
        "preliminary_action" => "Güvenli şablonlar ve hazır kütüphaneleri baştan sağla"
      },
      "complexity" => {
        "abstraction" => "Yetkilendirmeyi tek bir politika arayüzünde topla",
        "intermediary" => "Kimlik ve hız sınırlamayı API geçidine devret",
        "segmentation" => "Sistemi en az yetkili güven bölgelerine ayır"
      }
    },
    "maintainability" => {
      "dependencies" => {
        "abstraction" => "Dış kütüphaneyi kendi küçük arayüzünün arkasına al",
        "intermediary" => "Bağımlılığı tek bir adaptör modülü üzerinden kullan",
        "segmentation" => "Ortak kodu yalnızca gerçekten paylaşan küçük iç modüllere ayır"
      },
      "speed" => {
        "abstraction" => "Kritik yolda ince, diğer yerlerde zengin soyutlama katmanları kullan",
        "bounded_caching" => "Katmanların tekrarladığı hesapları sınırlı önbellekle azalt",
        "feedback" => "Yeniden düzenlemeleri performans ölçümleriyle denetle"
      },
      "delivery" => {
        "risk_based_review" => "İnceleme derinliğini değişikliğin riskine göre belirle",
        "progressive_validation" => "Otomatik lint, test ve analizden geçen kodu insana gönder",
        "segmentation" => "Büyük değişiklikleri küçük ve bağımsız incelemelere böl"
      },
      "reliability" => {
        "progressive_validation" => "Yeniden düzenlemeyi testlerle küçük adımlarda doğrula",
        "intermediary" => "Eski ve yeni kod arasında geçiş katmanı (strangler) kullan",
        "feedback" => "Üretim hata metriklerine göre değişikliği geri al veya ilerlet"
      }
    },
    "reliability" => {
      "speed" => {
        "async_queue" => "Yeniden denemeleri ve yan etkileri asenkron kuyruğa taşı",
        "parallel_processing" => "İsteği yedek kopyalara paralel gönderip ilk geçerli yanıtı al",
        "dynamics" => "Zaman aşımı ve devre kesici eşiklerini koşullara göre uyarla"
      },
      "memory" => {
        "segmentation" => "Hata alanlarını yalıtılmış küçük bölmelere (bulkhead) ayır",
        "bounded_caching" => "Yedek veriyi sınırlı boyutlu bir yedek önbellekte tut",
        "dynamics" => "Kopya sayısını sağlık ve yük durumuna göre değiştir"
      },
      "delivery" => {
        "risk_based_review" => "Riskli yollara insan incelemesi, düşük riske otomatik kontrol uygula",
        "progressive_validation" => "Kanarya yayını ile değişikliği kademeli olarak aç",
        "feedback" => "Hata bütçesine göre yayın hızını ayarla"
      },
      "complexity" => {
        "intermediary" => "Yeniden deneme ve devre kesmeyi servis ağı veya aracıya bırak",
        "abstraction" => "Hata yönetimini tek ve ortak bir arayüzde standartlaştır",
        "preliminary_action" => "Geri alma planını ve sağlık kontrollerini önceden hazırla"
      }
    }
  }.freeze

  module_function

  def problem_candidates
    PROBLEMS.merge(OTHER => OTHER_LABEL)
  end

  def contradiction_candidates(problem)
    row = CELLS[problem.to_s]
    return {} unless row

    row.keys.to_h { |id| [id, CHARACTERISTICS.fetch(id)] }.merge(OTHER => OTHER_LABEL)
  end

  def supported?(problem, characteristic)
    !CELLS.dig(problem.to_s, characteristic.to_s).nil?
  end

  # Returns {} for unsupported pairs: the caller must abstain.
  def solution_candidates(problem, characteristic)
    cell = CELLS.dig(problem.to_s, characteristic.to_s)
    return {} unless cell

    cell.to_h do |id, action|
      principle = PRINCIPLES.fetch(id)
      [id, "#{principle.name} (#{principle.tag}): #{action}"]
    end.merge(OTHER => OTHER_LABEL)
  end

  def pairs
    CELLS.flat_map { |problem, row| row.keys.map { |characteristic| [problem, characteristic] } }
  end
end
