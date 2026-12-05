# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "stringio"
require_relative "../lib/game"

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
  PRICING = {
    data: { id: DecisionClient::MODEL, endpoints: [{ pricing: { prompt: "0", completion: "0", discount: 0 } }] }
  }.freeze

  # Replays queued POST responses; GET returns the (fake) price list.
  class Transport
    attr_reader :requests

    def initialize(*posts, pricing: [200, JSON.generate(PRICING)])
      @posts = posts
      @pricing = pricing
      @requests = []
    end

    def posts = requests.select { |r| r[:method] == :post }

    def call(method, uri, headers, body)
      @requests << { method: method, uri: uri, headers: headers, body: body }
      reply = method == :get ? @pricing : @posts.shift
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

  module_function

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
