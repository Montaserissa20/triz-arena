# frozen_string_literal: true

require_relative "evaluation"
require_relative "game_score"
require_relative "report"
require_relative "voting"

# Turkish terminal output for the multi-model voting application.
class VotingReport
  REASONS = {
    primary: "Birincil modelin en olası seçeneği",
    primary_confident: "Birincil model yeterince emin; ikinci görüş istenmedi",
    primary_none: "Birincil model Hiçbiri seçti; karar verilmedi",
    secondary_none: "İkincil model Hiçbiri seçti; karar verilmedi",
    voted: "İki dağılımın ortalamasıyla oylama",
    tie: "Eşitlik; karar verilmedi",
    primary_failed: "Birincil model yanıtı alınamadı veya geçersiz",
    secondary_failed: "İkincil model yanıtı alınamadı veya geçersiz"
  }.freeze
  OUTCOMES = { correct: "DOĞRU", incorrect: "YANLIŞ", abstained: "ÇEKİMSER" }.freeze
  SIMULATION_BANNER = "ÇEVRİMDIŞI SİMÜLASYON — olasılıklar elle yazılmış fikstürlerdir, gerçek model yanıtı DEĞİLDİR."

  def initialize(output, color: false)
    @out = output
    @base = Report.new(output, color: color)
  end

  def heading(text) = @base.heading(text)

  def paint(text, style) = @base.paint(text, style)

  def puts(text = "") = @out.puts(text)

  def banner(primary:, secondary:, threshold:, simulated:)
    heading("GÜVEN TABANLI UYARLANABİLİR ÇOKLU MODEL OYLAMASI")
    puts "YZM379 — Vaka 23: Çoklu model oylaması (Ruby kod çıktısı tahmini)"
    puts "Birincil model : #{primary}"
    puts "İkincil model  : #{secondary}"
    puts "Güven eşiği    : #{format('%.2f', threshold)}"
    puts paint(simulated ? SIMULATION_BANNER : "Mod: CANLI (OpenRouter Decisions API, yalnızca ücretsiz modeller)",
               simulated ? :warn : :good)
    puts "Her istemde 'q' ile çıkabilirsiniz."
  end

  def menu
    heading("ANA MENÜ")
    ["Canlı karar testi", "Üç stratejinin karşılaştırılması", "Beş koşuluk benchmark", "Oyun modu",
     "Ölçüm sonuçları", "Çıkış"].each_with_index { |item, i| puts "#{i + 1}) #{item}" }
  end

  def case_list(case_set)
    case_set.cases.each_with_index do |c, i|
      puts format("%2d) %s [%s, %s] %s", i + 1, c.id, c.workload, c.difficulty, c.title)
    end
  end

  def case_screen(ruby_case, workloads)
    heading("VAKA #{ruby_case.id}: #{ruby_case.title}")
    puts "İş yükü: #{workloads.fetch(ruby_case.workload)} | Zorluk: #{ruby_case.difficulty}"
    puts "Ruby 3.4 kodu:"
    ruby_case.code.each_line { |line| puts "  | #{line.chomp}" }
    puts "Seçenekler:"
    ruby_case.options.each_with_index { |o, i| puts "  #{i + 1}) [#{o.id}] #{o.label}" }
  end

  def distribution(title, probabilities, ruby_case, mark: nil)
    puts "#{title}:"
    rows = Voting.ranked(probabilities).map do |id, p|
      [id, truncate(ruby_case.label(id), 46), format("%5.1f%%", p * 100), ("#" * (p * 20).round).ljust(20),
       id == mark ? "<" : ""]
    end
    @base.table(%w[Kimlik Seçenek Olasılık Dağılım Seçim], rows)
  end

  # Strategy C decision screen.
  def decision_screen(ruby_case, decision, run, elapsed_ms, gold, threshold:, simulated:)
    heading("KARAR (Strateji C — uyarlanabilir oylama)")
    primary = decision.primary
    puts "Birincil model: #{run.requests.first&.model || '-'}"
    if primary.ok?
      distribution("Birincil dağılım", primary.probabilities, ruby_case, mark: Voting.unique_top(primary.probabilities))
      puts "Birincil güven (en yüksek olasılık): #{format('%.3f', decision.confidence)} | Eşik: #{format('%.2f', threshold)}"
    else
      puts paint("Birincil model sonucu yok: #{primary.message}", :bad)
    end
    puts "İkinci görüş gerekli mi? #{second_opinion_text(decision)}"
    if decision.secondary
      puts "İkincil model: #{run.requests[1]&.model || '-'}"
      if decision.secondary.ok?
        distribution("İkincil dağılım", decision.secondary.probabilities, ruby_case,
                     mark: Voting.unique_top(decision.secondary.probabilities))
      else
        puts paint("İkincil model sonucu yok: #{decision.secondary.message}", :bad)
      end
    end
    distribution("Birleşik dağılım ((p1 + p2) / 2)", decision.combined, ruby_case, mark: Voting.unique_top(decision.combined)) if decision.combined
    final_and_reveal(ruby_case, decision, gold)
    latency(run, elapsed_ms, simulated)
    puts "Model çağrısı sayısı: #{decision.invocations}"
  end

  def final_and_reveal(ruby_case, decision, gold)
    final = decision.final ? "[#{decision.final}] #{ruby_case.label(decision.final)}" : "KARAR YOK (çekimser)"
    puts "Nihai karar: #{final}"
    puts "Gerekçe: #{REASONS.fetch(decision.reason, decision.reason.to_s)}"
    puts "-" * 40
    puts "Doğru cevap (karardan sonra açıklandı): [#{gold.answer}] #{ruby_case.label(gold.answer)}"
    puts "Açıklama: #{gold.explanation}"
    outcome = Evaluation.outcome(decision.final, gold.answer)
    puts "Sonuç: #{paint(OUTCOMES.fetch(outcome), outcome == :correct ? :good : :warn)}"
  end

  def latency(run, elapsed_ms, simulated)
    if simulated
      puts "Gecikme: simülasyon (ölçülmedi)"
      return
    end
    per_request = run.requests.map { |r| "#{r.model.split('/').last}: #{format('%.1f', r.latency_ms)} ms" }
    puts "Karar gecikmesi (CLOCK_MONOTONIC, uçtan uca): #{format('%.1f', elapsed_ms)} ms"
    puts "İstek gecikmeleri: #{per_request.join(', ')}" unless per_request.empty?
  end

  def second_opinion_text(decision)
    return "Evet — güven eşiğin altında veya en yüksek olasılıkta eşitlik" if decision.escalated

    case decision.reason
    when :primary_none then "Hayır — birincil model Hiçbiri seçti, hemen çekimser kalındı"
    when :primary_failed then "Hayır — birincil yanıt yok; uydurma karar üretilmedi"
    else "Hayır — güven eşiğe eşit veya üstünde"
    end
  end

  def comparison(ruby_case, rows, gold, simulated:)
    heading("ÜÇ STRATEJİ: #{ruby_case.id}")
    puts paint(simulated ? SIMULATION_BANNER : "Üç strateji aynı iki gerçek çağrıdan türetildi; gecikme = kullanılan çağrıların ölçülen süreleri toplamı.", :dim)
    table_rows = rows.map do |strategy, decision, latency_ms|
      outcome = Evaluation.outcome(decision.final, gold.answer)
      [strategy.key, strategy.name, decision.final || "-", OUTCOMES.fetch(outcome), decision.invocations,
       latency_ms ? format("%.1f", latency_ms) : "simüle"]
    end
    @base.table(%w[Kod Strateji Karar Sonuç Model-çağrısı Gecikme-ms], table_rows)
    puts "Doğru cevap: [#{gold.answer}] #{ruby_case.label(gold.answer)}"
  end

  def game_rules
    heading("OYUN MODU")
    puts "Önce siz tahmin edin; model (Strateji C) arka planda aynı anda karar verir."
    puts "Doğru: +#{GameScore::CORRECT_POINTS} puan | Yanlış: #{GameScore::WRONG_PENALTY} ceza puanı"
    puts "Rozetler:"
    GameScore::BADGES.each_value { |text| puts "  * #{text}" }
  end

  def game_round(ruby_case, player, decision, gold, elapsed_ms, earned, simulated:)
    heading("TUR SONUCU")
    puts "Sizin cevabınız : [#{player}] #{ruby_case.label(player)} -> #{player == gold.answer ? paint('DOĞRU', :good) : paint('YANLIŞ', :bad)}"
    model = decision&.final ? "[#{decision.final}] #{ruby_case.label(decision.final)}" : "karar yok"
    outcome = Evaluation.outcome(decision&.final, gold.answer)
    puts "Modelin cevabı  : #{model} -> #{OUTCOMES.fetch(outcome)}"
    puts "İkinci görüş    : #{decision&.escalated ? 'evet' : 'hayır'} | Model çağrısı: #{decision&.invocations || 0}"
    puts "Gecikme         : #{simulated || elapsed_ms.nil? ? 'simülasyon / ölçülmedi' : "#{format('%.1f', elapsed_ms)} ms"}"
    puts "Doğru cevap     : [#{gold.answer}] #{ruby_case.label(gold.answer)}"
    puts "Açıklama        : #{gold.explanation}"
    earned.each { |badge| puts paint("Yeni rozet: #{GameScore::BADGES.fetch(badge)}", :good) }
  end

  def game_summary(score)
    heading("OYUN ÖZETİ")
    latencies = score.latencies
    @base.table(%w[Ölçüt Değer], [
                  ["Tur", score.rounds], ["Doğru", score.player_correct], ["Yanlış", score.player_incorrect],
                  ["Ceza puanı", score.penalty], ["Toplam puan", score.score],
                  ["Oyuncu doğruluğu %", fmt(score.player_accuracy)], ["Model doğruluğu %", fmt(score.model_accuracy)],
                  ["Ortalama model gecikmesi ms", latencies.empty? ? "-" : fmt(latencies.sum / latencies.size)],
                  ["Rozetler", score.badges.empty? ? "-" : score.badges.map { |b| GameScore::BADGES.fetch(b).split(' — ').first }.join(", ")]
                ])
  end

  private

  def fmt(value) = value.nil? ? "-" : format("%.1f", value)

  def truncate(text, size) = text.length > size ? "#{text[0, size - 3]}..." : text
end
