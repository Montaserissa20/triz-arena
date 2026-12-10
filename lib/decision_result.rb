# frozen_string_literal: true

# Immutable outcome of one Decision API question. A failed result never
# carries probabilities, so callers cannot score it by accident.
DecisionResult = Data.define(:status, :probabilities, :choice, :latency_ms,
                             :error_code, :message, :model, :cost, :reported_confidence) do
  def self.success(probabilities:, choice:, latency_ms:, model: nil, cost: nil, reported_confidence: nil)
    new(status: :ok, probabilities: probabilities.transform_keys(&:to_s).freeze,
        choice: choice.to_s, latency_ms: latency_ms, error_code: nil,
        message: nil, model: model, cost: cost, reported_confidence: reported_confidence)
  end

  def self.failure(error_code, message, latency_ms: nil, model: nil, cost: nil)
    new(status: :failed, probabilities: {}.freeze, choice: nil, latency_ms: latency_ms,
        error_code: error_code, message: message, model: model, cost: cost, reported_confidence: nil)
  end

  def ok? = status == :ok

  # Highest probability first; equal probabilities are ordered by id so that
  # the ranking is deterministic.
  def ranked
    probabilities.sort_by { |id, probability| [-probability, id] }
  end

  def top = ranked[0]

  def second = ranked[1]

  def top_tie?
    return false unless second

    (top.last - second.last).abs < 1e-9
  end

  def probability_of(id) = probabilities[id.to_s]
end
