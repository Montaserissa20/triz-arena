# frozen_string_literal: true

require "fileutils"
require "json"
require_relative "evaluation"

# Writes benchmark measurements to JSON and CSV, then builds the Markdown
# summary by reading the JSON file back (the summary never sees anything that
# is not in the exported file).
module ResultStore
  DEFAULT_DIR = File.expand_path("../results", __dir__)
  JSON_FILE = "benchmark.json"
  CSV_FILE = "benchmark_runs.csv"
  SUMMARY_FILE = "SUMMARY.md"
  PAIRS = [%w[A B], %w[B C], %w[A C]].freeze
  # Hypothetical USD per 1M input tokens, from the paid V1.2 siblings listed on
  # OpenRouter on 2026-12-10. Used only for a clearly labelled SIMULATED cost.
  SIMULATED_RATES = {
    "perplexity/pplx-decider-flash-v1.3:free" => 0.01,
    "perplexity/pplx-decider-v1.3:free" => 0.02
  }.freeze

  module_function

  def write(report, dir = DEFAULT_DIR)
    FileUtils.mkdir_p(dir)
    json_path = File.join(dir, JSON_FILE)
    File.write(json_path, "#{JSON.pretty_generate(report)}\n")
    File.write(File.join(dir, CSV_FILE), csv(report.fetch("runs")))
    summary_path = File.join(dir, SUMMARY_FILE)
    File.write(summary_path, summary(JSON.parse(File.read(json_path))))
    { json: json_path, csv: File.join(dir, CSV_FILE), summary: summary_path }
  end

  def csv(rows)
    return "" if rows.empty?

    headers = rows.first.keys
    lines = [headers] + rows.map { |row| headers.map { |h| row[h] } }
    "#{lines.map { |cells| cells.map { |c| csv_cell(c) }.join(',') }.join("\n")}\n"
  end

  def csv_cell(value)
    text = value.nil? ? "" : value.to_s
    text.match?(/[",\n\r]/) ? "\"#{text.gsub('"', '""')}\"" : text
  end

  def fmt(value, digits = 1)
    value.nil? ? "-" : format("%.#{digits}f", value)
  end

  def mean_sd(values, digits = 1)
    return "-" if values.empty?

    sd = Evaluation.stdev(values)
    sd ? "#{fmt(Evaluation.mean(values), digits)} ± #{fmt(sd, digits)}" : fmt(Evaluation.mean(values), digits)
  end

  def complete_rows(doc)
    doc.fetch("runs").group_by { |r| r["run_id"] }
       .select { |_, rows| rows.size == 3 && rows.all? { |r| r["status"] == "ok" } }
       .values.flatten
  end

  def summary(doc)
    meta = doc.fetch("meta")
    rows = complete_rows(doc)
    out = []
    out << "# Benchmark özeti (#{meta['mode'] == 'live' ? 'CANLI ölçüm' : 'ÇEVRİMDIŞI SİMÜLASYON'})"
    out << ""
    out << "> Bu dosya `results/#{JSON_FILE}` dosyasından otomatik üretilmiştir; elle düzenlenmemelidir."
    out << ""
    out << "| Alan | Değer |"
    out << "| - | - |"
    [["Durum", "#{meta['status']} (#{meta['runs_completed']}/#{meta['runs_requested']} koşu tamamlandı)"],
     ["Durma nedeni", meta["stop_reason"] || "-"], ["Başlangıç (UTC)", meta["started_at"]],
     ["Birincil model", "`#{meta['primary_model']}`"], ["İkincil model", "`#{meta['secondary_model']}`"],
     ["Güven eşiği", meta["threshold"]], ["Vaka sayısı", meta["case_count"]], ["Ruby", meta["ruby_version"]],
     ["HTTP çıkarım isteği", meta["inference_requests"]]].each { |k, v| out << "| #{k} | #{v} |" }
    out << ""
    out.concat(run_table(doc.fetch("runs")))
    if rows.empty?
      out << ""
      out << "Tamamlanmış koşu yok; ortalama ve karşılaştırma hesaplanmadı."
    else
      out.concat(aggregate_table(rows))
      out.concat(comparison_table(rows))
      out.concat(cost_section(doc, rows))
      out.concat(case_table(doc, rows))
    end
    out << ""
    out << "Tanımlar: doğruluk = doğru / toplam; yanıtlanan doğruluk = doğru / (doğru + yanlış); " \
           "kapsama = (doğru + yanlış) / toplam. Çekimser: karar yok veya yanıtlanabilir vakada Hiçbiri. " \
           "Süre: stratejinin CLOCK_MONOTONIC ile ölçülen gerçek duvar saati süresi; vaka başı değer amortize edilmiştir."
    "#{out.join("\n")}\n"
  end

  def run_table(runs)
    out = ["", "## Koşu bazında ölçümler", "",
           "| Koşu | Sıra | Strateji | Durum | D/Y/Ç | Doğruluk % | Yanıtlanan doğr. % | Kapsama % | Süre ms | ms/vaka (amortize) | İstek | Model-vaka | İkinci görüş % | Girdi token | Bildirilen ücret |",
           "| - | - | - | - | - | - | - | - | - | - | - | - | - | - | - |"]
    runs.each do |r|
      out << "| #{r['run_id']} | #{r['order']} | #{r['strategy']} #{r['strategy_name']} | #{r['status']}#{r['error'] ? " (#{r['error']})" : ''} | " \
             "#{r['correct']}/#{r['incorrect']}/#{r['abstained']} | #{fmt(r['accuracy_pct'])} | #{fmt(r['answered_accuracy_pct'])} | " \
             "#{fmt(r['coverage_pct'])} | #{fmt(r['elapsed_ms'])} | #{fmt(r['amortized_ms_per_case'])} | #{r['requests']} | " \
             "#{r['model_case_evaluations']} | #{fmt(r['escalation_rate_pct'])} | #{r['input_tokens']} | " \
             "#{r['cost_reported'] ? r['reported_cost'] : 'bildirilmedi'} |"
    end
    out
  end

  def by_strategy(rows) = rows.group_by { |r| r["strategy"] }.sort.to_h

  def aggregate_table(rows)
    out = ["", "## Ortalama ± standart sapma (tamamlanan koşular)", "",
           "| Strateji | Koşu | Doğruluk % | Yanıtlanan doğr. % | Kapsama % | Süre ms | ms/vaka | İstek | Model-vaka | İkinci görüş % | Girdi token |",
           "| - | - | - | - | - | - | - | - | - | - | - |"]
    by_strategy(rows).each do |key, group|
      values = ->(field) { group.filter_map { |r| r[field] } }
      out << "| #{key} #{group.first['strategy_name']} | #{group.size} | #{mean_sd(values.call('accuracy_pct'))} | " \
             "#{mean_sd(values.call('answered_accuracy_pct'))} | #{mean_sd(values.call('coverage_pct'))} | " \
             "#{mean_sd(values.call('elapsed_ms'))} | #{mean_sd(values.call('amortized_ms_per_case'))} | " \
             "#{mean_sd(values.call('requests'))} | #{mean_sd(values.call('model_case_evaluations'))} | " \
             "#{mean_sd(values.call('escalation_rate_pct'))} | #{mean_sd(values.call('input_tokens'), 0)} |"
    end
    out
  end

  def change_pct(base, other)
    base.nil? || base.zero? || other.nil? ? nil : (other - base) / base * 100.0
  end

  def comparison_table(rows)
    groups = by_strategy(rows)
    out = ["", "## Karşılaştırmalar (ikinci strateji − birinci)", "",
           "Doğruluk farkı yüzde puandır (koşu bazında eşleştirilmiş fark, ortalama ± s.s.). " \
           "Diğer sütunlar ortalamalara göre yüzde değişimdir; negatif değer azalma demektir.", "",
           "| Karşılaştırma | Doğruluk farkı (yp) | Kapsama farkı (yp) | Süre değişimi % | İstek değişimi % | Model-vaka değişimi % | Girdi token değişimi % |",
           "| - | - | - | - | - | - | - |"]
    PAIRS.each do |first, second|
      a = groups[first]
      b = groups[second]
      next unless a && b

      paired = ->(field) do
        a.filter_map do |ra|
          rb = b.detect { |r| r["run_id"] == ra["run_id"] }
          rb && ra[field] && rb[field] ? rb[field] - ra[field] : nil
        end
      end
      mean = ->(group, field) { Evaluation.mean(group.filter_map { |r| r[field] }) }
      out << "| #{first} → #{second} | #{mean_sd(paired.call('accuracy_pct'))} | #{mean_sd(paired.call('coverage_pct'))} | " \
             "#{fmt(change_pct(mean.call(a, 'elapsed_ms'), mean.call(b, 'elapsed_ms')))} | " \
             "#{fmt(change_pct(mean.call(a, 'requests'), mean.call(b, 'requests')))} | " \
             "#{fmt(change_pct(mean.call(a, 'model_case_evaluations'), mean.call(b, 'model_case_evaluations')))} | " \
             "#{fmt(change_pct(mean.call(a, 'input_tokens'), mean.call(b, 'input_tokens')))} |"
    end
    out
  end

  def cost_section(doc, rows)
    run_ids = rows.map { |r| r["run_id"] }.uniq
    requests = doc.fetch("requests").select { |r| run_ids.include?(r["run_id"]) }
    out = ["", "## Maliyet", "",
           "| Strateji | Bildirilen toplam ücret (kredi) | Ücret alanı her yanıtta var mı | SİMÜLE maliyet / koşu (USD) |",
           "| - | - | - | - |"]
    requests.group_by { |r| r["strategy"] }.sort.each do |key, group|
      simulated = group.sum { |r| r["input_tokens"].to_i * SIMULATED_RATES.fetch(r["model"], 0) / 1_000_000.0 }
      out << "| #{key} | #{group.sum { |r| r['cost'].to_f }} | #{group.none? { |r| r['cost'].nil? } ? 'evet' : 'hayır'} | " \
             "#{format('%.8f', simulated / run_ids.size)} |"
    end
    out << ""
    out << "SİMÜLE maliyet gerçek bir ücret değildir: girdi token sayısı, ücretli V1.2 kardeş modellerin liste " \
           "fiyatlarıyla (flash 0,01 $/1M, standart 0,02 $/1M; 2026-12-10) çarpılmıştır. Bildirilen ücret 0 ise " \
           "gerçek dolar tasarrufu iddia edilmez."
    out
  end

  def case_table(doc, rows)
    run_ids = rows.map { |r| r["run_id"] }.uniq
    decisions = doc.fetch("decisions").select { |d| run_ids.include?(d["run_id"]) }
    out = ["", "## Vaka bazında doğru sayısı (#{run_ids.size} koşu)", "",
           "| Vaka | İş yükü | Altın | A doğru | B doğru | C doğru | C ikinci görüş |", "| - | - | - | - | - | - | - |"]
    decisions.group_by { |d| d["case_id"] }.sort.each do |id, group|
      count = ->(key) { group.count { |d| d["strategy"] == key && d["outcome"] == "correct" } }
      escalated = group.count { |d| d["strategy"] == "C" && d["escalated"] }
      out << "| #{id} | #{group.first['workload']} | #{group.first['gold']} | #{count.call('A')} | #{count.call('B')} | " \
             "#{count.call('C')} | #{escalated} |"
    end
    workload_lines = decisions.group_by { |d| [d["workload"], d["strategy"]] }.sort.map do |(workload, key), group|
      "#{workload}/#{key}: #{fmt(Evaluation.percentage(group.count { |d| d['outcome'] == 'correct' }, group.size))}%"
    end
    out << ""
    out << "İş yükü bazında doğruluk: #{workload_lines.join(', ')}"
    out
  end
end
