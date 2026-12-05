# frozen_string_literal: true

require_relative "scoring"

# Turkish terminal report. Colors are optional; without them the output is
# plain text with ASCII table borders.
class Report
  # Classroom reference given by the instructor; not measured by this project.
  SYSTEM2_REFERENCE_SECONDS = (5.0..11.0)
  COLORS = { title: "1;36", good: "32", warn: "33", bad: "31", dim: "2" }.freeze

  VERDICT_TEXT = {
    accepted: "Kabul edildi",
    player_abstained: "Oyuncu 'Diğer / hiçbiri' seçti",
    provider_failure: "Model değerlendirmesi alınamadı",
    tie: "Belirsiz: en yüksek olasılıkta eşitlik",
    model_abstained: "Model 'Diğer / hiçbiri' seçti",
    low_confidence: "Belirsiz: güven eşiğin altında",
    unsupported: "Matris bu çelişkiyi desteklemiyor"
  }.freeze

  def initialize(output, color: false)
    @out = output
    @color = color
  end

  def paint(text, style)
    @color ? "\e[#{COLORS.fetch(style)}m#{text}\e[0m" : text
  end

  def heading(text)
    @out.puts
    @out.puts paint("=== #{text} ===", :title)
  end

  def table(headers, rows)
    widths = headers.each_index.map { |i| [headers, *rows].map { |row| row[i].to_s.length }.max }
    border = "+#{widths.map { |w| '-' * (w + 2) }.join('+')}+"
    line = ->(row) { "|#{row.each_with_index.map { |cell, i| " #{cell.to_s.ljust(widths[i])} " }.join('|')}|" }
    @out.puts border
    @out.puts line.call(headers)
    @out.puts border
    rows.each { |row| @out.puts line.call(row) }
    @out.puts border
  end

  # round: Game::Round
  def round(round)
    heading("TRIZ ARENA RAPORU")
    @out.puts "Problem ifadesi : #{round.intent}"
    @out.puts "Mühendislik sorunu : #{selection(round, :problem)}"
    @out.puts "Çelişki (kötüleşen) : #{selection(round, :contradiction)}"
    @out.puts "TRIZ çözümü : #{selection(round, :solution)}"
    round.stages.each { |stage| stage_report(stage) }
    summary(round)
    speed(round.latencies)
  end

  def speed(latencies)
    heading("HIZ KARŞILAŞTIRMASI")
    if latencies.empty?
      @out.puts "Ölçülmüş başarılı karar yok; hız karşılaştırması yapılamadı."
      return
    end

    average = latencies.sum / latencies.size
    low, high = SYSTEM2_REFERENCE_SECONDS.minmax.map { |s| s * 1000.0 / average }
    @out.puts "Ölçülen (System 1, Decision API):"
    latencies.each_with_index { |ms, i| @out.puts "  Karar #{i + 1}: #{format('%.1f', ms)} ms" }
    @out.puts "  Ortalama: #{format('%.1f', average)} ms"
    @out.puts "Sınıf referansı (System 2, üretken LLM; burada ÖLÇÜLMEDİ): " \
              "#{SYSTEM2_REFERENCE_SECONDS.min.to_i}-#{SYSTEM2_REFERENCE_SECONDS.max.to_i} sn"
    @out.puts "Referansa göre yaklaşık hız oranı: #{format('%.1f', low)}x - #{format('%.1f', high)}x"
  end

  def statistics(stats)
    heading("TOPLAM İSTATİSTİKLER")
    scores = stats.fetch(:scores)
    latencies = stats.fetch(:latencies)
    rows = [
      ["Oynanan tur", stats.fetch(:rounds)],
      ["Puanlanan tur", scores.size],
      ["Tamamlanamayan tur", stats.fetch(:rounds) - scores.size],
      ["Ortalama puan", scores.empty? ? "-" : format("%.1f", scores.sum.to_f / scores.size)],
      ["En iyi puan", scores.max || "-"],
      ["Başarılı karar sayısı", latencies.size],
      ["Ortalama gecikme (ms)", latencies.empty? ? "-" : format("%.1f", latencies.sum / latencies.size)]
    ]
    table(["Ölçüt", "Değer"], rows)
  end

  private

  def selection(round, key)
    stage = round.stages.find { |s| s.key == key }
    stage ? stage.label(stage.player_choice) : "(bu aşamaya gelinmedi)"
  end

  def stage_report(stage)
    heading(stage.title)
    @out.puts "Oyuncu seçimi : #{stage.label(stage.player_choice)}"
    result = stage.result
    if result&.ok?
      distribution(stage, result)
      @out.puts "En yüksek olasılık : #{described(stage, result.top)}"
      @out.puts "İkinci olasılık : #{described(stage, result.second)}" if result.second
    else
      @out.puts paint("Model sonucu yok: #{result&.message || 'istek tamamlanmadı'}", :bad)
      @out.puts "Olasılık üretilmedi."
    end
    @out.puts "Gecikme : #{result&.latency_ms ? "#{format('%.1f', result.latency_ms)} ms" : '-'}"
    style = stage.verdict == :accepted ? :good : :warn
    @out.puts "Durum : #{paint(VERDICT_TEXT.fetch(stage.verdict), style)}"
    @out.puts "Ceza puanı : #{stage.penalty ? format('%.1f', stage.penalty) : 'uygulanmadı'}"
  end

  def distribution(stage, result)
    rows = result.ranked.map do |id, probability|
      marks = []
      marks << "oyuncu" if id == stage.player_choice
      marks << "model" if id == result.top.first
      [stage.short_label(id), format("%5.1f%%", probability * 100),
       ("#" * (probability * 20).round).ljust(20), marks.join("+")]
    end
    table(%w[Aday Olasılık Dağılım Seçen], rows)
  end

  def described(stage, entry)
    id, probability = entry
    "#{stage.short_label(id)} (#{format('%.1f', probability * 100)}%)"
  end

  def summary(round)
    heading("SONUÇ")
    if round.score
      @out.puts paint("Toplam puan : #{round.score}/100", :good)
      @out.puts "Seviye : #{Scoring.level(round.score)}"
      @out.puts paint("Puan modelle uyumu ölçer; mühendislik doğruluğunu ölçmez.", :dim)
    else
      @out.puts paint("TUR TAMAMLANAMADI - puan verilmedi, ceza uygulanmadı.", :warn)
      @out.puts "Neden: #{VERDICT_TEXT.fetch(round.stop_reason)}"
      @out.puts "Senaryoyu daha ayrıntılı yazabilir veya turu elle tekrar deneyebilirsiniz."
    end
  end
end
