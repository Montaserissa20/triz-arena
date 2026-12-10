# frozen_string_literal: true

require_relative "test_helper"

# Offline tests for the two-model, batched, budget-sharing DecisionClient.
class TestMultiModelClient < Minitest::Test
  FLASH = DecisionClient::FLASH_MODEL
  STANDARD = DecisionClient::MODEL
  SERVED_FLASH = "perplexity/pplx-decider-flash-v1.3-20261112"
  QUESTIONS = {
    "c01" => { instructions: "q1", candidates: { "a" => "A", "b" => "B", "hicbiri" => "None" } },
    "c02" => { instructions: "q2", candidates: { "a" => "A", "b" => "B", "hicbiri" => "None" } }
  }.freeze
  GOOD = { "a" => 0.7, "b" => 0.2, "hicbiri" => 0.1 }.freeze

  def client(transport, model: FLASH, guard: nil, env: Fakes::FAKE_ENV)
    DecisionClient.new(model: model, transport: transport, env: env, guard: guard)
  end

  def answer(probabilities, type: "choice")
    { type: type, choice: "a", probabilities: probabilities, confidence: 0.6 }
  end

  def reply(answers, model: SERVED_FLASH, cost: 0)
    [200, JSON.generate(model: model, answers: answers,
                        usage: { input_tokens: 321, output_tokens: 2, cost: cost })]
  end

  def batch(transport, **options) = client(transport, **options).decide_batch(state: "s", questions: QUESTIONS)

  def test_both_free_models_are_allowed_and_others_rejected
    assert_equal [FLASH, STANDARD], DecisionClient::ALLOWED_MODELS
    DecisionClient::ALLOWED_MODELS.each { |m| assert_equal m, DecisionClient.new(model: m, env: {}).model }
    ["perplexity/pplx-decider-flash-v1.3", "perplexity/pplx-decider-flash-v1.2", "~perplexity/pplx-decider-flash-latest:free",
     "openai/gpt-6-luna-decisions", "typesafe/jev-1.14", "", nil].each do |model|
      assert_raises(DecisionClient::PaidModelError, model.inspect) { DecisionClient.new(model: model) }
    end
    assert_raises(DecisionClient::PaidModelError) { DecisionClient.new(model: FLASH, fallback_models: [STANDARD]) }
  end

  def test_batched_request_contract
    transport = Fakes::Transport.new(reply({ c01: answer(GOOD), c02: answer(GOOD) }))
    result = batch(transport)

    get, post = transport.requests
    assert_equal "/api/v1/models/#{FLASH}/endpoints", get[:uri].path
    refute get[:headers].key?("Authorization")
    body = JSON.parse(post[:body])
    assert_equal FLASH, body["model"]
    assert_equal %w[c01 c02], body["questions"].keys
    assert(body["questions"].values.all? { |q| q["type"] == "choice" })
    assert_equal QUESTIONS["c02"][:candidates], body.dig("questions", "c02", "criteria")
    assert_equal({ "allow_fallbacks" => false, "max_price" => { "prompt" => "0", "completion" => "0" } }, body["provider"])
    assert(result.results.values.all?(&:ok?))
    assert_in_delta 0.6, result.results["c01"].reported_confidence
    request = result.request
    assert request.ok?
    assert_equal [FLASH, SERVED_FLASH, 2, 321, 2, 0], request.to_h.values_at(:model, :served_model, :questions, :input_tokens, :output_tokens, :cost)
  end

  def test_pricing_for_another_model_is_rejected
    pricing = [200, JSON.generate(data: { id: STANDARD, endpoints: [{ pricing: { prompt: "0", completion: "0" } }] })]
    transport = Fakes::Transport.new(pricing: pricing)
    result = batch(transport)

    assert_equal [:cost_unverified], result.results.values.map(&:error_code).uniq
    assert_nil result.request
    assert_empty transport.posts
  end

  def test_per_question_failures_stay_local
    transport = Fakes::Transport.new(reply({ c01: answer(GOOD), c02: { type: "refusal" } }))
    result = batch(transport)

    assert result.results["c01"].ok?
    assert_equal :refusal, result.results["c02"].error_code
    assert result.request.ok?
  end

  def test_missing_answer_and_malformed_probabilities
    cases = {
      nil => :invalid_response,
      answer(nil) => :invalid_response,
      answer({ "a" => 0.7, "b" => 0.3 }) => :invalid_response,
      answer({ "a" => 0.7, "b" => 0.2, "hicbiri" => 0.1, "z" => 0.0 }) => :invalid_response,
      answer({ "a" => "0.7", "b" => 0.2, "hicbiri" => 0.1 }) => :invalid_response,
      answer({ "a" => 1.5, "b" => -0.4, "hicbiri" => -0.1 }) => :invalid_response,
      answer({ "a" => 0.5, "b" => 0.2, "hicbiri" => 0.1 }) => :invalid_response,
      answer(GOOD, type: "score") => :invalid_response
    }
    cases.each do |second, code|
      answers = { c01: answer(GOOD) }
      answers[:c02] = second if second
      result = batch(Fakes::Transport.new(reply(answers)))

      assert result.results["c01"].ok?, second.inspect
      assert_equal code, result.results["c02"].error_code, second.inspect
      assert_empty result.results["c02"].probabilities
    end
  end

  def test_whole_batch_rejections
    {
      reply({ c01: answer(GOOD), c02: answer(GOOD), c99: answer(GOOD) }) => :invalid_response,
      reply({ c01: answer(GOOD), c02: answer(GOOD) }, model: "perplexity/pplx-decider-v1.3-20261112") => :invalid_response,
      [200, '{"model":"x","answers":{"c01":{"type":"choice","choice":"a","probabilities":{"a":0.5,"a":0.5}}}}'] => :invalid_json,
      [200, "not json"] => :invalid_json
    }.each do |response, code|
      result = batch(Fakes::Transport.new(response))

      assert_equal [code], result.results.values.map(&:error_code).uniq
      refute result.request.ok?
    end
  end

  def test_duplicate_or_invalid_ids_in_the_request_are_programming_errors
    subject = client(Fakes::Transport.new)
    duplicate = { "c01" => { instructions: "q", candidates: { a: "A", "a" => "A2", "hicbiri" => "N" } } }
    assert_raises(ArgumentError) { subject.decide_batch(state: "s", questions: duplicate) }
    assert_raises(ArgumentError) { subject.decide_batch(state: "s", questions: { "bad key!" => QUESTIONS["c01"] }) }
    assert_raises(ArgumentError) { subject.decide_batch(state: "s", questions: { c01: QUESTIONS["c01"], "c01" => QUESTIONS["c01"] }) }
    assert_raises(ArgumentError) { subject.decide_batch(state: "s", questions: {}) }
  end

  def test_shared_budget_spans_both_clients
    guard = RequestGuard.new(limit: 2)
    transport = Fakes::Transport.new(reply({ c01: answer(GOOD), c02: answer(GOOD) }),
                                     reply({ c01: answer(GOOD), c02: answer(GOOD) }, model: "perplexity/pplx-decider-v1.3"))
    flash = client(transport, guard: guard)
    standard = client(transport, model: STANDARD, guard: guard)

    assert flash.decide_batch(state: "s", questions: QUESTIONS).request.ok?
    assert standard.decide_batch(state: "s", questions: QUESTIONS).request.ok?
    third = flash.decide_batch(state: "s", questions: QUESTIONS)
    assert_equal [:request_budget], third.results.values.map(&:error_code).uniq
    assert_equal 2, guard.count
    assert_equal 2, transport.posts.size
  end

  def test_payment_required_on_one_client_stops_the_other
    guard = RequestGuard.new
    transport = Fakes::Transport.new([402, "{}"])
    client(transport, guard: guard).decide_batch(state: "s", questions: QUESTIONS)
    second = client(transport, model: STANDARD, guard: guard).decide_batch(state: "s", questions: QUESTIONS)

    assert guard.locked?
    assert_equal [:locked], second.results.values.map(&:error_code).uniq
    assert_equal 1, transport.posts.size
  end

  def test_reported_cost_on_one_client_stops_the_other
    guard = RequestGuard.new
    transport = Fakes::Transport.new(reply({ c01: answer(GOOD), c02: answer(GOOD) }, cost: 0.0001))
    first = client(transport, guard: guard).decide_batch(state: "s", questions: QUESTIONS)
    second = client(transport, model: STANDARD, guard: guard)

    assert_equal [:cost_violation], first.results.values.map(&:error_code).uniq
    assert_equal :locked, second.preflight.error_code
    assert_equal 1, transport.posts.size
  end

  def test_missing_credentials_send_nothing_for_either_model
    [FLASH, STANDARD].each do |model|
      transport = Fakes::Transport.new
      result = batch(transport, model: model, env: {})

      assert_equal [:missing_credentials], result.results.values.map(&:error_code).uniq
      assert_empty transport.requests
    end
  end

  def test_errors_and_timeouts_are_recorded_without_retry
    { [429, "{}"] => :rate_limited, [503, "{}"] => :server_error, Net::ReadTimeout => :timeout,
      Errno::ECONNREFUSED => :connection }.each do |response, code|
      transport = Fakes::Transport.new(response)
      result = batch(transport)

      assert_equal [code], result.results.values.map(&:error_code).uniq
      assert_equal code, result.request.error_code
      refute_nil result.request.latency_ms
      assert_equal 1, transport.posts.size
    end
  end

  def test_preflight_forces_a_fresh_price_check
    transport = Fakes::Transport.new
    subject = client(transport)
    3.times { assert_nil subject.preflight }
    subject.preflight(force: true)

    assert_equal 2, transport.requests.count { |r| r[:method] == :get }
  end

  def test_request_guard_is_thread_safe_and_validates_limit
    guard = RequestGuard.new(limit: 5)
    results = Array.new(20) { Thread.new { guard.reserve } }.map(&:value)

    assert_equal 5, results.count(:ok)
    assert_equal 15, results.count(:exhausted)
    assert_equal 0, guard.remaining
    guard.lock!("stop")
    guard.lock!("later reason ignored")
    assert_equal "stop", guard.locked_reason
    assert_equal :locked, guard.reserve
    assert_raises(ArgumentError) { RequestGuard.new(limit: -1) }
    assert_raises(ArgumentError) { RequestGuard.new(limit: 1.5) }
  end
end
