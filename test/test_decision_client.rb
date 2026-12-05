# frozen_string_literal: true

require_relative "test_helper"

class TestDecisionClient < Minitest::Test
  CANDIDATES = { "a" => "A", "b" => "B", "other" => "Diğer" }.freeze
  GOOD = { "a" => 0.7, "b" => 0.2, "other" => 0.1 }.freeze

  def client(transport, env: Fakes::FAKE_ENV, **options)
    DecisionClient.new(transport: transport, env: env, **options)
  end

  def decide(client) = client.decide(state: "x", instructions: "y", candidates: CANDIDATES)

  def result_for(reply) = decide(client(Fakes::Transport.new(reply)))

  def test_success_and_request_contract
    transport = Fakes::Transport.new(Fakes.response(GOOD))
    result = decide(client(transport))

    assert result.ok?
    assert_equal "a", result.choice
    assert_equal GOOD, result.probabilities
    post = transport.posts.fetch(0)
    assert_equal "https://openrouter.ai/api/alpha/decisions", post[:uri].to_s
    assert_equal "Bearer fake-test-key", post[:headers]["Authorization"]
    body = JSON.parse(post[:body])
    assert_equal "perplexity/pplx-decider-v1.3:free", body["model"]
    assert_equal "choice", body.dig("questions", "decision", "type")
    assert_equal CANDIDATES, body.dig("questions", "decision", "criteria")
    assert_equal false, body.dig("provider", "allow_fallbacks")
    assert_equal({ "prompt" => "0", "completion" => "0" }, body.dig("provider", "max_price"))
    refute body.key?("models")
  end

  def test_pricing_check_sends_no_credential_and_precedes_inference
    transport = Fakes::Transport.new(Fakes.response(GOOD), Fakes.response(GOOD))
    subject = client(transport)
    2.times { decide(subject) }

    assert_equal %i[get post post], transport.requests.map { |r| r[:method] }
    refute transport.requests.first[:headers].key?("Authorization")
  end

  def test_symbol_candidate_keys_are_normalised
    transport = Fakes::Transport.new(Fakes.response(GOOD))
    result = client(transport).decide(state: "x", instructions: "y", candidates: { a: "A", b: "B", other: "D" })

    assert result.ok?
    assert_in_delta 0.7, result.probability_of(:a)
  end

  def test_paid_model_identifiers_are_rejected
    ["perplexity/pplx-decider-v1.3", "perplexity/pplx-decider-v1.2", "typesafe/jev-1.14",
     "~perplexity/pplx-decider-latest:free"].each do |model|
      assert_raises(DecisionClient::PaidModelError, model) { DecisionClient.new(model: model) }
    end
  end

  def test_fallback_models_are_rejected
    ["perplexity/pplx-decider-v1.3", "perplexity/pplx-decider-flash-v1.3:free"].each do |fallback|
      assert_raises(DecisionClient::PaidModelError) { DecisionClient.new(fallback_models: [fallback]) }
    end
  end

  def test_non_zero_or_missing_pricing_blocks_inference
    listings = [
      { data: { id: DecisionClient::MODEL, endpoints: [{ pricing: { prompt: "0.00000002", completion: "0" } }] } },
      { data: { id: DecisionClient::MODEL, endpoints: [{ pricing: { prompt: "0", completion: "0", request: "0.001" } }] } },
      { data: { id: DecisionClient::MODEL, endpoints: [] } },
      { data: { id: "other/model", endpoints: [{ pricing: { prompt: "0", completion: "0" } }] } }
    ].map { |l| [200, JSON.generate(l)] }

    (listings + [[500, ""], [200, "not json"], Net::OpenTimeout, SocketError]).each do |pricing|
      transport = Fakes::Transport.new(pricing: pricing)
      result = decide(client(transport))

      assert_equal :cost_unverified, result.error_code
      assert_empty transport.posts
    end
  end

  def test_missing_and_blank_credentials_make_no_request
    [{}, { "triz-arena" => "  " }].each do |env|
      transport = Fakes::Transport.new
      result = decide(client(transport, env: env))

      assert_equal :missing_credentials, result.error_code
      assert_empty transport.requests
    end
  end

  def test_invalid_json
    assert_equal :invalid_json, result_for([200, "<html>"]).error_code
  end

  def test_structurally_invalid_responses
    model = "perplexity/pplx-decider-v1.3:free"
    ["[]", "{}", JSON.generate(model: model), JSON.generate(model: model, answers: []),
     JSON.generate(model: model, answers: { decision: { type: "noul" } }),
     JSON.generate(model: model, answers: { decision: { type: "choice" } })].each do |body|
      result = result_for([200, body])

      assert_equal :invalid_response, result.error_code, body
      assert_empty result.probabilities
    end
  end

  def test_invalid_probabilities
    [
      { "a" => 0.9, "b" => 0.9, "other" => 0.1 },
      { "a" => 0.2, "b" => 0.1, "other" => 0.1 },
      { "a" => 1.2, "b" => -0.2, "other" => 0.0 },
      { "a" => "0.7", "b" => 0.2, "other" => 0.1 },
      { "a" => nil, "b" => 0.9, "other" => 0.1 },
      { "a" => 0.9, "b" => 0.1 }
    ].each do |probabilities|
      reply = Fakes.response(probabilities, choice: "a")

      assert_equal :invalid_response, result_for(reply).error_code, probabilities.inspect
    end
  end

  def test_small_rounding_error_is_accepted
    assert result_for(Fakes.response({ "a" => 0.67, "b" => 0.17, "other" => 0.17 })).ok?
  end

  def test_unknown_candidate_ids
    extra = { "a" => 0.7, "b" => 0.1, "zzz" => 0.2 }
    assert_equal :invalid_response, result_for(Fakes.response(extra)).error_code
    assert_equal :invalid_response, result_for(Fakes.response(GOOD, choice: "zzz")).error_code
  end

  def test_choice_must_match_highest_probability
    assert_equal :invalid_response, result_for(Fakes.response(GOOD, choice: "b")).error_code
  end

  def test_unexpected_served_model_is_rejected
    result = result_for(Fakes.response(GOOD, model: "typesafe/jev-1.14"))

    assert_equal :invalid_response, result.error_code
  end

  def test_refusal
    body = JSON.generate(model: "perplexity/pplx-decider-v1.3", answers: { decision: { type: "refusal" } })

    assert_equal :refusal, result_for([200, body]).error_code
  end

  def test_reported_cost_locks_the_client
    transport = Fakes::Transport.new(Fakes.response(GOOD, cost: 0.00001), Fakes.response(GOOD))
    subject = client(transport)

    assert_equal :cost_violation, decide(subject).error_code
    assert_equal :locked, decide(subject).error_code
    assert_equal 1, transport.posts.size
  end

  def test_payment_required_locks_the_client
    transport = Fakes::Transport.new([402, "{}"])
    subject = client(transport)

    assert_equal :payment_required, decide(subject).error_code
    assert_equal :locked, decide(subject).error_code
    assert_equal 1, transport.posts.size
  end

  def test_http_errors_and_rate_limit_are_not_retried
    {
      400 => :bad_request, 401 => :unauthorized, 403 => :forbidden, 404 => :model_unavailable,
      429 => :rate_limited, 500 => :server_error, 503 => :server_error, 302 => :http_error
    }.each do |status, code|
      transport = Fakes::Transport.new([status, "secret body"])
      result = decide(client(transport))

      assert_equal code, result.error_code, status.to_s
      refute_includes result.message, "secret body"
      assert_empty result.probabilities
      assert_equal 1, transport.posts.size
    end
  end

  def test_timeouts_and_connection_failures
    { Net::OpenTimeout => :timeout, Net::ReadTimeout => :timeout,
      SocketError => :connection, Errno::ECONNRESET => :connection,
      OpenSSL::SSL::SSLError => :connection }.each do |error, code|
      assert_equal code, result_for(error).error_code, error.name
    end
  end

  def test_latency_uses_the_monotonic_clock_around_the_post
    ticks = [10.0, 20.0, 20.1523]
    transport = Fakes::Transport.new(Fakes.response(GOOD))
    result = decide(client(transport, clock: -> { ticks.shift }))

    assert_in_delta 152.3, result.latency_ms, 0.05
  end

  def test_default_clock_measures_real_elapsed_time
    slow = lambda do |_|
      sleep 0.03
      Fakes.response(GOOD)
    end

    assert_operator result_for(slow).latency_ms, :>=, 25
  end

  def test_request_budget
    transport = Fakes::Transport.new(Fakes.response(GOOD))
    subject = client(transport, max_requests: 1)
    decide(subject)

    assert_equal :request_budget, decide(subject).error_code
    assert_equal 1, subject.request_count
  end

  def test_offline_guard_blocks_real_connections
    before = NetworkGuard.attempts
    assert_raises(NetworkGuard::Violation) do
      DecisionClient::HttpTransport.new.call(:get, DecisionClient::PRICING_URI, {}, nil)
    end
    assert_equal before + 1, NetworkGuard.attempts
  end
end
