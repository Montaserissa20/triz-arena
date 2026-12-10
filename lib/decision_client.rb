# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "uri"
require_relative "decision_result"
require_relative "request_guard"
require_relative "strict_json"

# Client for OpenRouter's Decisions API, restricted to two free models.
#
# Zero-cost policy enforced here:
#   * only ALLOWED_MODELS are accepted, and no fallback model can be configured;
#   * the public price list is checked before inference (no credential sent);
#   * the request forbids provider fallbacks and sets a maximum price of 0;
#   * any sign of a charge (HTTP 402 or usage.cost > 0) locks the shared
#     RequestGuard, which stops every client that shares it.
class DecisionClient
  MODEL = "perplexity/pplx-decider-v1.3:free"
  FLASH_MODEL = "perplexity/pplx-decider-flash-v1.3:free"
  ALLOWED_MODELS = [FLASH_MODEL, MODEL].freeze
  ENDPOINT = URI("https://openrouter.ai/api/alpha/decisions")
  KEY_NAME = "triz-arena"
  QUESTION_ID = "decision"
  QUESTION_KEY = /\A[A-Za-z0-9_-]{1,64}\z/
  # Tolerance for rounded probabilities around the documented sum of 1.0.
  SUM_TOLERANCE = 0.02
  PRICE_CHECK_TTL = 300

  def self.pricing_uri(model) = URI("https://openrouter.ai/api/v1/models/#{model}/endpoints")

  PRICING_URI = pricing_uri(MODEL)

  class PaidModelError < ArgumentError; end
  class InvalidResponse < StandardError; end

  # One HTTP inference request, recorded for measurement.
  RequestRecord = Data.define(:model, :served_model, :questions, :latency_ms, :http_status,
                              :error_code, :input_tokens, :output_tokens, :cost) do
    def ok? = error_code.nil?
  end

  # results: { question_id => DecisionResult }; request is nil when no HTTP
  # inference request was sent.
  BatchResult = Data.define(:results, :request)

  # Thin Net::HTTP wrapper. Tests inject a fake object with the same #call.
  class HttpTransport
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30

    def call(method, uri, headers, body)
      request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
      headers.each { |name, value| request[name] = value }
      request.body = body if body
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: OPEN_TIMEOUT,
                                          read_timeout: READ_TIMEOUT,
                                          write_timeout: OPEN_TIMEOUT,
                                          max_retries: 0) do |http|
        response = http.request(request)
        [response.code.to_i, response.body.to_s.dup.force_encoding(Encoding::UTF_8)]
      end
    end
  end

  attr_reader :model, :guard, :request_count

  def initialize(model: MODEL, fallback_models: [], transport: HttpTransport.new,
                 env: ENV, clock: nil, max_requests: nil, guard: nil)
    raise PaidModelError, "İzin verilmeyen model: #{model}" unless ALLOWED_MODELS.include?(model)
    raise PaidModelError, "Yedek (fallback) model yasaktır." unless Array(fallback_models).empty?

    @model = model
    @served_model = %r{\A#{Regexp.escape(model.delete_suffix(':free'))}(-\d{8})?(:free)?\z}
    @pricing_uri = self.class.pricing_uri(model)
    @transport = transport
    @env = env
    @clock = clock || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    @guard = guard || RequestGuard.new(limit: max_requests)
    @request_count = 0
    @price_checked_at = nil
  end

  # Single question. candidates: { id => description }.
  def decide(state:, instructions:, candidates:)
    batch = decide_batch(state: state, questions: { QUESTION_ID => { instructions: instructions, candidates: candidates } })
    batch.results.fetch(QUESTION_ID)
  end

  # Several named choice questions in one request.
  # questions: { id => { instructions:, candidates: { option_id => text } } }
  def decide_batch(state:, questions:)
    questions = normalize_questions(questions)
    failure = preflight
    return failed_batch(questions, failure) if failure

    case @guard.reserve
    when :locked then failed_batch(questions, DecisionResult.failure(:locked, @guard.locked_reason))
    when :exhausted
      failed_batch(questions, DecisionResult.failure(:request_budget, "Ortak istek sınırına (#{@guard.limit}) ulaşıldı."))
    else perform(api_key, state, questions)
    end
  end

  # nil when a request may be sent; otherwise the failure that blocks it.
  def preflight(force: false)
    return DecisionResult.failure(:locked, @guard.locked_reason) if @guard.locked?
    unless api_key
      return DecisionResult.failure(:missing_credentials,
                                    "'#{KEY_NAME}' ortam değişkeni tanımlı değil veya boş.")
    end

    @price_checked_at = nil if force
    verify_free_pricing
  end

  private

  def api_key
    value = @env.fetch(KEY_NAME).to_s.strip
    value.empty? ? nil : value
  rescue KeyError
    nil
  end

  def normalize_questions(questions)
    raise ArgumentError, "en az bir soru gerekli" unless questions.is_a?(Hash) && !questions.empty?

    normalized = questions.to_h do |id, spec|
      id = id.to_s
      raise ArgumentError, "geçersiz soru kimliği: #{id.inspect}" unless id.match?(QUESTION_KEY)

      candidates = spec.fetch(:candidates)
      ids = candidates.keys.map(&:to_s)
      raise ArgumentError, "#{id}: yinelenen aday kimliği" unless ids.uniq.size == ids.size
      raise ArgumentError, "#{id}: en az iki aday gerekli" if ids.size < 2

      [id, { instructions: spec.fetch(:instructions).to_s, candidates: candidates.transform_keys(&:to_s) }]
    end
    raise ArgumentError, "yinelenen soru kimliği" unless normalized.size == questions.size

    normalized
  end

  def failed_batch(questions, failure)
    BatchResult.new(results: questions.keys.to_h { |id| [id, failure] }, request: nil)
  end

  # Returns nil when every listed price is zero, otherwise a failure result.
  def verify_free_pricing
    now = @clock.call
    return nil if @price_checked_at && now - @price_checked_at < PRICE_CHECK_TTL

    status, body = @transport.call(:get, @pricing_uri, { "Accept" => "application/json" }, nil)
    return unverified("fiyat sorgusu HTTP #{status}") unless status == 200

    document = JSON.parse(body)
    data = document.is_a?(Hash) ? document["data"] : nil
    return unverified("beklenmeyen fiyat yanıtı") unless data.is_a?(Hash) && data["id"] == @model

    endpoints = data["endpoints"]
    unless endpoints.is_a?(Array) && !endpoints.empty?
      return unverified("ücretsiz uç nokta şu anda listelenmiyor")
    end
    return unverified("sıfır olmayan fiyat bulundu") unless endpoints.all? { |e| free_endpoint?(e) }

    @price_checked_at = now
    nil
  rescue JSON::ParserError
    unverified("fiyat yanıtı geçerli JSON değil")
  rescue Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
    unverified("bağlantı hatası: #{e.class}")
  end

  def free_endpoint?(endpoint)
    pricing = endpoint.is_a?(Hash) ? endpoint["pricing"] : nil
    return false unless pricing.is_a?(Hash) && pricing.key?("prompt") && pricing.key?("completion")

    pricing.reject { |name, _| name == "discount" }
           .values.all? { |price| Float(price.to_s, exception: false)&.zero? }
  end

  def unverified(detail)
    DecisionResult.failure(:cost_unverified,
                           "Sıfır maliyet doğrulanamadı (#{@model}: #{detail}); istek gönderilmedi.")
  end

  def request_body(state, questions)
    JSON.generate(
      model: @model,
      state: state,
      questions: questions.transform_values do |q|
        { type: "choice", instructions: q.fetch(:instructions), criteria: q.fetch(:candidates) }
      end,
      provider: { allow_fallbacks: false, max_price: { prompt: "0", completion: "0" } }
    )
  end

  def perform(key, state, questions)
    headers = { "Authorization" => "Bearer #{key}", "Content-Type" => "application/json" }
    body = request_body(state, questions)
    @request_count += 1
    started = @clock.call
    begin
      status, response_body = @transport.call(:post, ENDPOINT, headers, body)
    rescue Timeout::Error
      return transport_failure(questions, started, :timeout, "Decision API zaman aşımına uğradı.")
    rescue SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
      return transport_failure(questions, started, :connection, "Bağlantı kurulamadı (#{e.class}).")
    end
    latency_ms = elapsed_ms(started)
    return http_failure(questions, status, latency_ms) unless status == 200

    parse(questions, response_body, latency_ms)
  end

  def elapsed_ms(started) = ((@clock.call - started) * 1000.0).round(1)

  def record(questions, latency_ms, status, error_code, served: nil, usage: {})
    RequestRecord.new(model: @model, served_model: served, questions: questions.size, latency_ms: latency_ms,
                      http_status: status, error_code: error_code,
                      input_tokens: usage[:input_tokens], output_tokens: usage[:output_tokens], cost: usage[:cost])
  end

  def transport_failure(questions, started, code, message)
    latency_ms = elapsed_ms(started)
    failure = DecisionResult.failure(code, message, latency_ms: latency_ms)
    BatchResult.new(results: questions.keys.to_h { |id| [id, failure] },
                    request: record(questions, latency_ms, nil, code))
  end

  # Response bodies are never echoed: only the status code is reported.
  def http_failure(questions, status, latency_ms)
    code, message =
      case status
      when 400 then [:bad_request, "İstek reddedildi"]
      when 401 then [:unauthorized, "API anahtarı kabul edilmedi"]
      when 402 then [:payment_required, "Sağlayıcı ödeme istiyor; yeni istek gönderilmeyecek"]
      when 403 then [:forbidden, "Erişim engellendi veya anahtar sınırı aşıldı"]
      when 404 then [:model_unavailable, "Ücretsiz model şu anda kullanılamıyor"]
      when 429 then [:rate_limited, "Ücretsiz kullanım sınırı aşıldı; daha sonra elle tekrar deneyin"]
      when 500..599 then [:server_error, "Sağlayıcı sunucu hatası"]
      else [:http_error, "Beklenmeyen HTTP yanıtı"]
      end
    @guard.lock!("#{message}.") if code == :payment_required
    failure = DecisionResult.failure(code, "#{message} (HTTP #{status}).", latency_ms: latency_ms)
    BatchResult.new(results: questions.keys.to_h { |id| [id, failure] },
                    request: record(questions, latency_ms, status, code))
  end

  def parse(questions, response_body, latency_ms)
    document = StrictJson.parse(response_body)
    raise InvalidResponse, "yanıt bir nesne değil" unless document.is_a?(Hash)

    usage = read_usage(document)
    cost = usage[:cost]
    if cost&.positive?
      @guard.lock!("Yanıtta ücret bildirildi; yeni istek gönderilmeyecek.")
      failure = DecisionResult.failure(:cost_violation, @guard.locked_reason, latency_ms: latency_ms, cost: cost)
      return whole_failure(questions, failure, latency_ms, :cost_violation, usage)
    end

    served = document["model"]
    raise InvalidResponse, "beklenmeyen model kimliği" unless served.is_a?(String) && served.match?(@served_model)

    answers = document["answers"]
    raise InvalidResponse, "cevaplar bulunamadı" unless answers.is_a?(Hash)
    raise InvalidResponse, "istenmeyen soru kimliği" unless (answers.keys - questions.keys).empty?

    results = questions.to_h do |id, spec|
      [id, parse_answer(answers[id], spec.fetch(:candidates).keys, latency_ms, served, cost)]
    end
    BatchResult.new(results: results, request: record(questions, latency_ms, 200, nil, served: served, usage: usage))
  rescue JSON::ParserError
    failure = DecisionResult.failure(:invalid_json, "Yanıt geçerli JSON değil.", latency_ms: latency_ms)
    whole_failure(questions, failure, latency_ms, :invalid_json)
  rescue InvalidResponse => e
    failure = DecisionResult.failure(:invalid_response, "Geçersiz yanıt: #{e.message}.", latency_ms: latency_ms)
    whole_failure(questions, failure, latency_ms, :invalid_response)
  end

  def whole_failure(questions, failure, latency_ms, code, usage = {})
    BatchResult.new(results: questions.keys.to_h { |id| [id, failure] },
                    request: record(questions, latency_ms, 200, code, usage: usage))
  end

  def read_usage(document)
    usage = document["usage"]
    return {} unless usage.is_a?(Hash)

    cost = usage["cost"]
    raise InvalidResponse, "maliyet alanı sayı değil" unless cost.nil? || cost.is_a?(Numeric)

    { input_tokens: integer_or_nil(usage["input_tokens"]), output_tokens: integer_or_nil(usage["output_tokens"]),
      cost: cost }
  end

  def integer_or_nil(value) = value.is_a?(Integer) ? value : nil

  def parse_answer(answer, candidate_ids, latency_ms, model, cost)
    raise InvalidResponse, "cevap bulunamadı" unless answer.is_a?(Hash)

    if answer["type"] == "refusal"
      return DecisionResult.failure(:refusal, "Model bu soruyu yanıtlamayı reddetti.",
                                    latency_ms: latency_ms, model: model, cost: cost)
    end
    raise InvalidResponse, "cevap tipi 'choice' değil" unless answer["type"] == "choice"

    probabilities = validate_probabilities(answer["probabilities"], candidate_ids)
    choice = validate_choice(answer["choice"], probabilities)
    confidence = answer["confidence"].is_a?(Numeric) ? answer["confidence"].to_f : nil
    DecisionResult.success(probabilities: probabilities, choice: choice, latency_ms: latency_ms,
                           model: model, cost: cost, reported_confidence: confidence)
  rescue InvalidResponse => e
    DecisionResult.failure(:invalid_response, "Geçersiz yanıt: #{e.message}.", latency_ms: latency_ms, model: model)
  end

  def validate_probabilities(raw, candidate_ids)
    raise InvalidResponse, "olasılık dağılımı yok" unless raw.is_a?(Hash) && !raw.empty?

    unknown = raw.keys - candidate_ids
    raise InvalidResponse, "bilinmeyen aday kimliği" unless unknown.empty?
    raise InvalidResponse, "eksik aday olasılığı" unless (candidate_ids - raw.keys).empty?

    valid = raw.values.all? { |v| v.is_a?(Numeric) && v.to_f.finite? && v >= 0 && v <= 1 }
    raise InvalidResponse, "olasılık 0-1 aralığında değil" unless valid
    raise InvalidResponse, "olasılıklar toplamı 1 değil" if (raw.values.sum - 1.0).abs > SUM_TOLERANCE

    raw.to_h { |id, value| [id, value.to_f] }
  end

  def validate_choice(choice, probabilities)
    raise InvalidResponse, "bilinmeyen seçim kimliği" unless probabilities.key?(choice)
    if probabilities.values.max - probabilities.fetch(choice) > SUM_TOLERANCE
      raise InvalidResponse, "seçim en yüksek olasılıkla uyuşmuyor"
    end

    choice
  end
end
