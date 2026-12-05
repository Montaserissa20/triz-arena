# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "uri"
require_relative "decision_result"

# Client for OpenRouter's Decisions API, restricted to one free model.
#
# Zero-cost policy enforced here:
#   * only MODEL is accepted, and no fallback model can be configured;
#   * the public price list is checked before inference (no credential sent);
#   * the request forbids provider fallbacks and sets a maximum price of 0;
#   * any sign of a charge (HTTP 402 or usage.cost > 0) locks the client.
class DecisionClient
  MODEL = "perplexity/pplx-decider-v1.3:free"
  ENDPOINT = URI("https://openrouter.ai/api/alpha/decisions")
  PRICING_URI = URI("https://openrouter.ai/api/v1/models/#{MODEL}/endpoints")
  KEY_NAME = "triz-arena"
  QUESTION_ID = "decision"
  # The response may report a dated build of the same model.
  SERVED_MODEL = %r{\Aperplexity/pplx-decider-v1\.3(-\d{8})?(:free)?\z}
  # Tolerance for rounded probabilities around the documented sum of 1.0.
  SUM_TOLERANCE = 0.02
  PRICE_CHECK_TTL = 300

  class PaidModelError < ArgumentError; end
  class InvalidResponse < StandardError; end

  # Thin Net::HTTP wrapper. Tests inject a fake object with the same #call.
  class HttpTransport
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 20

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

  attr_reader :request_count

  def initialize(model: MODEL, fallback_models: [], transport: HttpTransport.new,
                 env: ENV, clock: nil, max_requests: nil)
    raise PaidModelError, "Yalnızca #{MODEL} kullanılabilir." unless model == MODEL
    raise PaidModelError, "Yedek (fallback) model yasaktır." unless Array(fallback_models).empty?

    @transport = transport
    @env = env
    @clock = clock || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    @max_requests = max_requests
    @request_count = 0
    @price_checked_at = nil
    @locked_reason = nil
  end

  # candidates: { id => description }. Always returns a DecisionResult.
  def decide(state:, instructions:, candidates:)
    candidates = candidates.transform_keys(&:to_s)
    return DecisionResult.failure(:locked, @locked_reason) if @locked_reason

    key = api_key
    unless key
      return DecisionResult.failure(:missing_credentials,
                                    "'#{KEY_NAME}' ortam değişkeni tanımlı değil veya boş.")
    end
    if @max_requests && @request_count >= @max_requests
      return DecisionResult.failure(:request_budget, "İstek sınırına (#{@max_requests}) ulaşıldı.")
    end

    price_failure = verify_free_pricing
    return price_failure if price_failure

    perform(key, state, instructions, candidates)
  end

  private

  def api_key
    value = @env.fetch(KEY_NAME).to_s.strip
    value.empty? ? nil : value
  rescue KeyError
    nil
  end

  # Returns nil when every listed price is zero, otherwise a failure result.
  def verify_free_pricing
    now = @clock.call
    return nil if @price_checked_at && now - @price_checked_at < PRICE_CHECK_TTL

    status, body = @transport.call(:get, PRICING_URI, { "Accept" => "application/json" }, nil)
    return unverified("fiyat sorgusu HTTP #{status}") unless status == 200

    document = JSON.parse(body)
    data = document.is_a?(Hash) ? document["data"] : nil
    return unverified("beklenmeyen fiyat yanıtı") unless data.is_a?(Hash) && data["id"] == MODEL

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
                           "Sıfır maliyet doğrulanamadı (#{detail}); istek gönderilmedi.")
  end

  def request_body(state, instructions, candidates)
    JSON.generate(
      model: MODEL,
      state: state,
      questions: {
        QUESTION_ID => { type: "choice", instructions: instructions, criteria: candidates }
      },
      provider: { allow_fallbacks: false, max_price: { prompt: "0", completion: "0" } }
    )
  end

  def perform(key, state, instructions, candidates)
    headers = { "Authorization" => "Bearer #{key}", "Content-Type" => "application/json" }
    body = request_body(state, instructions, candidates)
    @request_count += 1
    started = @clock.call
    status, response_body = @transport.call(:post, ENDPOINT, headers, body)
    latency_ms = ((@clock.call - started) * 1000.0).round(1)
    return http_failure(status, latency_ms) unless status == 200

    parse(response_body, candidates.keys, latency_ms)
  rescue Timeout::Error
    DecisionResult.failure(:timeout, "Decision API zaman aşımına uğradı.")
  rescue SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
    DecisionResult.failure(:connection, "Bağlantı kurulamadı (#{e.class}).")
  end

  # Response bodies are never echoed: only the status code is reported.
  def http_failure(status, latency_ms)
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
    @locked_reason = "#{message}." if code == :payment_required
    DecisionResult.failure(code, "#{message} (HTTP #{status}).", latency_ms: latency_ms)
  end

  def parse(response_body, candidate_ids, latency_ms)
    document = JSON.parse(response_body)
    raise InvalidResponse, "yanıt bir nesne değil" unless document.is_a?(Hash)

    cost = verify_cost(document)
    if cost&.positive?
      @locked_reason = "Yanıtta ücret bildirildi; yeni istek gönderilmeyecek."
      return DecisionResult.failure(:cost_violation, @locked_reason, latency_ms: latency_ms, cost: cost)
    end

    model = document["model"]
    raise InvalidResponse, "beklenmeyen model kimliği" unless model.is_a?(String) && model.match?(SERVED_MODEL)

    answers = document["answers"]
    answer = answers.is_a?(Hash) ? answers[QUESTION_ID] : nil
    raise InvalidResponse, "cevap bulunamadı" unless answer.is_a?(Hash)

    if answer["type"] == "refusal"
      return DecisionResult.failure(:refusal, "Model bu soruyu yanıtlamayı reddetti.",
                                    latency_ms: latency_ms, model: model, cost: cost)
    end
    raise InvalidResponse, "cevap tipi 'choice' değil" unless answer["type"] == "choice"

    probabilities = validate_probabilities(answer["probabilities"], candidate_ids)
    choice = validate_choice(answer["choice"], probabilities)
    DecisionResult.success(probabilities: probabilities, choice: choice,
                           latency_ms: latency_ms, model: model, cost: cost)
  rescue JSON::ParserError
    DecisionResult.failure(:invalid_json, "Yanıt geçerli JSON değil.", latency_ms: latency_ms)
  rescue InvalidResponse => e
    DecisionResult.failure(:invalid_response, "Geçersiz yanıt: #{e.message}.", latency_ms: latency_ms)
  end

  def verify_cost(document)
    usage = document["usage"]
    cost = usage.is_a?(Hash) ? usage["cost"] : nil
    return nil if cost.nil?
    raise InvalidResponse, "maliyet alanı sayı değil" unless cost.is_a?(Numeric)

    cost
  end

  def validate_probabilities(raw, candidate_ids)
    raise InvalidResponse, "olasılık dağılımı yok" unless raw.is_a?(Hash) && !raw.empty?

    unknown = raw.keys - candidate_ids
    raise InvalidResponse, "bilinmeyen aday kimliği" unless unknown.empty?
    raise InvalidResponse, "eksik aday olasılığı" unless (candidate_ids - raw.keys).empty?

    valid = raw.values.all? { |v| v.is_a?(Numeric) && v.to_f.finite? && v >= 0 && v <= 1 }
    raise InvalidResponse, "olasılık 0-1 aralığında değil" unless valid
    raise InvalidResponse, "olasılıklar toplamı 1 değil" if (raw.values.sum - 1.0).abs > SUM_TOLERANCE

    raw.transform_values(&:to_f)
  end

  def validate_choice(choice, probabilities)
    raise InvalidResponse, "bilinmeyen seçim kimliği" unless probabilities.key?(choice)
    if probabilities.values.max - probabilities.fetch(choice) > SUM_TOLERANCE
      raise InvalidResponse, "seçim en yüksek olasılıkla uyuşmuyor"
    end

    choice
  end
end
