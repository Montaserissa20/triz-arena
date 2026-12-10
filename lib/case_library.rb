# frozen_string_literal: true

require_relative "strict_json"

# Loads and validates the benchmark cases (inference input) and the gold
# labels (evaluation only). The two live in separate files, and nothing in
# this module copies gold data into a RubyCase.
module CaseLibrary
  NONE = "hicbiri"
  DATA_DIR = File.expand_path("../data", __dir__)
  CASES_PATH = File.join(DATA_DIR, "cases.json")
  GOLD_PATH = File.join(DATA_DIR, "gold.json")
  CASE_ID = /\Ac\d{2}\z/
  OPTION_ID = /\A([a-z]|hicbiri)\z/
  ERROR_CLASS = /\A[A-Z]\w*(::[A-Z]\w*)*\z/
  CASE_KEYS = %w[id workload difficulty title code options].freeze
  DIFFICULTIES = %w[kolay orta zor].freeze

  class InvalidData < StandardError; end

  CaseOption = Data.define(:id, :kind, :value) do
    def none? = kind == :none

    # Turkish text for the terminal.
    def label
      case kind
      when :output then value.empty? ? "Çıktı: (hiçbir şey yazdırmaz)" : "Çıktı: #{value.gsub("\n", '\n')}"
      when :error then "Hata: #{value} yükseltilir"
      else "Hiçbiri (seçeneklerin hiçbiri doğru değil)"
      end
    end

    # Text sent to the decision model as this option's criterion.
    def criterion
      case kind
      when :output then value.empty? ? "Prints nothing to standard output." : "Prints exactly:\n#{value}"
      when :error then "Raises #{value}."
      else "None of the other options is the exact result."
      end
    end
  end

  RubyCase = Data.define(:id, :workload, :difficulty, :title, :code, :options) do
    def option(id) = options.detect { |o| o.id == id.to_s }

    def option_ids = options.map(&:id)

    def candidates = options.to_h { |o| [o.id, o.criterion] }

    def label(id) = option(id)&.label || "-"
  end

  CaseSet = Data.define(:workloads, :cases) do
    def fetch(id) = cases.detect { |c| c.id == id.to_s } || raise(KeyError, "bilinmeyen vaka: #{id}")

    def by_workload(key) = cases.select { |c| c.workload == key }
  end

  GoldLabel = Data.define(:answer, :explanation)

  module_function

  def load_cases(path = CASES_PATH)
    document = parse(path)
    workloads = document.fetch("workloads") { invalid("workloads eksik") }
    invalid("workloads bir nesne olmalı") unless workloads.is_a?(Hash) && !workloads.empty?
    raw = document.fetch("cases") { invalid("cases eksik") }
    invalid("cases bir dizi olmalı") unless raw.is_a?(Array) && !raw.empty?

    cases = raw.map { |entry| build_case(entry, workloads) }
    duplicates = cases.map(&:id).tally.select { |_, n| n > 1 }.keys
    invalid("yinelenen vaka kimliği: #{duplicates.join(', ')}") unless duplicates.empty?
    CaseSet.new(workloads: workloads.to_h.freeze, cases: cases.freeze)
  end

  def load_gold(case_set, path = GOLD_PATH)
    labels = parse(path).fetch("labels") { invalid("labels eksik") }
    invalid("labels bir nesne olmalı") unless labels.is_a?(Hash)
    ids = case_set.cases.map(&:id)
    invalid("altın etiket kümesi vakalarla uyuşmuyor") unless labels.keys.sort == ids.sort

    labels.to_h do |id, entry|
      answer = entry.is_a?(Hash) ? entry["answer"] : nil
      explanation = entry.is_a?(Hash) ? entry["explanation"].to_s.strip : ""
      invalid("#{id}: geçersiz altın etiket") unless case_set.fetch(id).option_ids.include?(answer)
      invalid("#{id}: açıklama eksik") if explanation.empty?
      [id, GoldLabel.new(answer: answer, explanation: explanation)]
    end.freeze
  end

  def parse(path)
    StrictJson.parse(File.read(path, encoding: "UTF-8"))
  rescue JSON::ParserError => e
    invalid("#{File.basename(path)} geçerli JSON değil (#{e.message.lines.first&.strip})")
  rescue SystemCallError
    invalid("#{path} okunamadı")
  end

  def build_case(entry, workloads)
    invalid("vaka bir nesne olmalı") unless entry.is_a?(Hash)
    id = entry["id"].to_s
    invalid("geçersiz vaka kimliği: #{id.inspect}") unless id.match?(CASE_ID)
    unexpected = entry.keys - CASE_KEYS
    invalid("#{id}: beklenmeyen alan(lar): #{unexpected.join(', ')}") unless unexpected.empty?
    invalid("#{id}: bilinmeyen iş yükü") unless workloads.key?(entry["workload"])
    invalid("#{id}: geçersiz zorluk") unless DIFFICULTIES.include?(entry["difficulty"])

    code = entry["code"]
    invalid("#{id}: kod satır dizisi olmalı") unless code.is_a?(Array) && code.all?(String) && !code.empty?
    title = entry["title"].to_s.strip
    invalid("#{id}: başlık eksik") if title.empty?

    RubyCase.new(id: id, workload: entry["workload"], difficulty: entry["difficulty"], title: title,
                 code: code.join("\n").freeze, options: build_options(id, entry["options"]))
  end

  def build_options(case_id, raw)
    invalid("#{case_id}: options dizi olmalı") unless raw.is_a?(Array)
    options = raw.map { |entry| build_option(case_id, entry) }
    ids = options.map(&:id)
    invalid("#{case_id}: yinelenen seçenek kimliği") unless ids.uniq.size == ids.size
    concrete = options.reject(&:none?)
    invalid("#{case_id}: en az 3 somut seçenek gerekli") if concrete.size < 3
    invalid("#{case_id}: 'hicbiri' son seçenek olmalı") unless options.last.none? && options.count(&:none?) == 1
    values = concrete.map { |o| [o.kind, o.value] }
    invalid("#{case_id}: yinelenen seçenek değeri") unless values.uniq.size == values.size
    options.freeze
  end

  def build_option(case_id, entry)
    invalid("#{case_id}: seçenek bir nesne olmalı") unless entry.is_a?(Hash)
    id = entry["id"].to_s
    invalid("#{case_id}: geçersiz seçenek kimliği #{id.inspect}") unless id.match?(OPTION_ID)
    kinds = entry.keys - ["id"]
    invalid("#{case_id}/#{id}: tam olarak bir sonuç alanı gerekli") unless kinds.size == 1

    case kinds.first
    when "output"
      invalid("#{case_id}/#{id}: çıktı string olmalı") unless entry["output"].is_a?(String)
      CaseOption.new(id: id, kind: :output, value: entry["output"].freeze)
    when "error"
      invalid("#{case_id}/#{id}: geçersiz hata sınıfı") unless entry["error"].to_s.match?(ERROR_CLASS)
      CaseOption.new(id: id, kind: :error, value: entry["error"].freeze)
    when "none"
      invalid("#{case_id}/#{id}: 'none' yalnızca hicbiri için") unless id == NONE && entry["none"] == true
      CaseOption.new(id: id, kind: :none, value: nil)
    else
      invalid("#{case_id}/#{id}: bilinmeyen sonuç alanı")
    end
  end

  def invalid(message) = raise(InvalidData, message)
end
