# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "stringio"
require_relative "../lib/game"
require_relative "../lib/voting_app"

# Offline guard for the whole suite: any attempt to open an HTTP connection
# raises. TracePoint observes calls without redefining anything.
module NetworkGuard
  class Violation < StandardError; end

  @attempts = 0
  class << self
    attr_accessor :attempts
  end

  TRACE = TracePoint.new(:call) do |tp|
    if tp.defined_class == Net::HTTP && tp.method_id == :connect
      NetworkGuard.attempts += 1
      raise Violation, "offline tests must not use the network"
    end
  end
  TRACE.enable
end

# Everything below is FAKE data used only by offline tests.
module Fakes
  FAKE_ENV = { "triz-arena" => "fake-test-key" }.freeze

  # Fake free price list for whichever model the pricing URI names.
  def self.free_pricing(uri)
    model = uri.path.delete_prefix("/api/v1/models/").delete_suffix("/endpoints")
    [200, JSON.generate(data: { id: model, endpoints: [{ pricing: { prompt: "0", completion: "0", discount: 0 } }] })]
  end

  # Replays queued POST responses; GET returns the (fake) price list.
  class Transport
    attr_reader :requests

    def initialize(*posts, pricing: nil)
      @posts = posts
      @pricing = pricing
      @requests = []
    end

    def posts = requests.select { |r| r[:method] == :post }

    def call(method, uri, headers, body)
      @requests << { method: method, uri: uri, headers: headers, body: body }
      reply = method == :get ? (@pricing || Fakes.free_pricing(uri)) : @posts.shift
      raise reply if reply.is_a?(Exception) || (reply.is_a?(Class) && reply <= Exception)
      return reply.call(JSON.parse(body)) if reply.respond_to?(:call)

      reply
    end
  end

  # Decision client double for CLI tests.
  class Client
    attr_reader :calls

    def initialize(&responder)
      @responder = responder
      @calls = []
    end

    def decide(state:, instructions:, candidates:)
      @calls << { state: state, instructions: instructions, candidates: candidates }
      @responder.call(candidates, @calls.size)
    end
  end

  # Duck-typed FAKE decision model for strategy, benchmark and CLI tests.
  # answers: { case_id => Hash distribution | Symbol per-question error code }
  # fail_on: batch numbers (1-based) that fail as a whole with request_error.
  class Decider
    attr_reader :model, :batches, :states, :preflights

    def initialize(model, answers = {}, default: nil, fail_on: [], request_error: :rate_limited,
                   preflight_error: nil, latency: 100.0)
      @model = model
      @answers = answers
      @default = default
      @fail_on = fail_on
      @request_error = request_error
      @preflight_error = preflight_error
      @latency = latency
      @batches = []
      @states = []
      @preflights = 0
    end

    def preflight(force: false)
      @preflights += 1
      @preflight_error && DecisionResult.failure(@preflight_error, "fake preflight failure")
    end

    def decide_batch(state:, questions:)
      @batches << questions
      @states << state
      ids = questions.keys.map(&:to_s)
      if @fail_on.include?(@batches.size)
        failure = DecisionResult.failure(@request_error, "fake request failure", latency_ms: @latency)
        return DecisionClient::BatchResult.new(results: ids.to_h { |id| [id, failure] },
                                               request: record(ids.size, @request_error))
      end

      results = ids.to_h { |id| [id, answer_for(id, questions.fetch(id))] }
      DecisionClient::BatchResult.new(results: results, request: record(ids.size, nil))
    end

    def asked_ids = @batches.flat_map { |q| q.keys.map(&:to_s) }

    private

    def answer_for(id, spec)
      answer = @answers.fetch(id) { @default&.call(spec.fetch(:candidates).keys) }
      case answer
      when Hash
        top = answer.max_by { |option, p| [p, option] }.first
        DecisionResult.success(probabilities: answer, choice: top, latency_ms: @latency, model: @model)
      when Symbol then DecisionResult.failure(answer, "fake #{answer}", latency_ms: @latency, model: @model)
      else raise ArgumentError, "no fake answer for #{id}"
      end
    end

    def record(questions, error)
      DecisionClient::RequestRecord.new(model: @model, served_model: @model, questions: questions, latency_ms: @latency,
                                        http_status: error ? 429 : 200, error_code: error,
                                        input_tokens: questions * 100, output_tokens: questions, cost: 0)
    end
  end

  # Clock that advances by `step` seconds on every call.
  def self.stepping_clock(step = 0.05)
    now = 0.0
    -> { now += step }
  end

  module_function

  # Distribution over option ids: `top` on favourite, the rest spread evenly.
  def dist(ids, favourite, top)
    rest = (1.0 - top) / (ids.size - 1)
    ids.to_h { |id| [id, id == favourite ? top : rest] }
  end

  # Puts `top` on the favourite and spreads the rest evenly.
  def distribution(ids, favourite, top = 0.7)
    rest = (1.0 - top) / (ids.size - 1)
    ids.to_h { |id| [id, id == favourite ? top : rest] }
  end

  def result(candidates, favourite: candidates.keys.first, top: 0.7, latency: 120.0)
    DecisionResult.success(probabilities: distribution(candidates.keys, favourite, top),
                           choice: favourite, latency_ms: latency)
  end

  def response(probabilities, choice: nil, model: "perplexity/pplx-decider-v1.3-20261112:free", cost: 0)
    choice ||= probabilities.max_by { |_, v| v }.first
    [200, JSON.generate(model: model,
                        answers: { decision: { type: "choice", choice: choice, probabilities: probabilities } },
                        usage: { input_tokens: 10, output_tokens: 1, cost: cost })]
  end
end
