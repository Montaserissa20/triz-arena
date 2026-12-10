# frozen_string_literal: true

require_relative "decision_client"
require_relative "strict_json"

# OFFLINE SIMULATION ONLY. Returns hand-written fixture probabilities from
# data/offline_demo.json so the demo works without internet. Its results are
# never written to results/ and are always labelled as simulated.
class FixtureClient
  PATH = File.expand_path("../data/offline_demo.json", __dir__)

  attr_reader :model

  def self.load(path = PATH) = StrictJson.parse(File.read(path, encoding: "UTF-8"))

  def initialize(model:, fixtures:)
    @model = model
    @fixtures = fixtures.fetch(model) { {} }
  end

  def simulated? = true

  def preflight(force: false) = nil

  def decide_batch(state:, questions:)
    results = questions.to_h do |id, spec|
      probabilities = @fixtures[id.to_s]
      result =
        if probabilities && probabilities.keys.sort == spec.fetch(:candidates).keys.map(&:to_s).sort
          top = probabilities.max_by { |option, p| [p, option] }.first
          DecisionResult.success(probabilities: probabilities, choice: top, latency_ms: nil, model: "#{@model} (simülasyon)")
        else
          DecisionResult.failure(:no_fixture, "Bu vaka için çevrimdışı fikstür yok.")
        end
      [id.to_s, result]
    end
    record = DecisionClient::RequestRecord.new(model: @model, served_model: "simülasyon", questions: questions.size,
                                               latency_ms: nil, http_status: nil, error_code: nil,
                                               input_tokens: nil, output_tokens: nil, cost: nil)
    DecisionClient::BatchResult.new(results: results, request: record)
  end
end

# Replays one already-received batch, so several strategies can be derived
# from the same real calls without sending new requests.
class ReplayClient
  attr_reader :model

  def initialize(model:, batch:)
    @model = model
    @batch = batch
  end

  def preflight(force: false) = nil

  def decide_batch(state:, questions:)
    ids = questions.keys.map(&:to_s)
    results = ids.to_h do |id|
      [id, @batch&.results&.[](id) || DecisionResult.failure(:not_requested, "Bu çağrı yapılmadı.")]
    end
    DecisionClient::BatchResult.new(results: results, request: @batch&.request)
  end
end
