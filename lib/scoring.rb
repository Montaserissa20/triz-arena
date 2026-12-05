# frozen_string_literal: true

require_relative "triz_matrix"

# Fail-closed decision policy and the deterministic scoring formula.
#
#   penalty_i = (p_max_i - p_player_i) * 100            (0..100)
#   score     = round(100 - sum(penalty_i) / n)         (0..100)
#
# The score measures agreement with the model, not engineering correctness.
module Scoring
  # Application policy, not a scientifically calibrated threshold.
  CONFIDENCE_THRESHOLD = 0.40
  STAGE_COUNT = 3

  LEVELS = [
    [90, "TRIZ Ustası"],
    [75, "Yenilikçi Mühendis"],
    [50, "Problem Çözücü"],
    [0, "TRIZ Çırağı"]
  ].freeze

  module_function

  # Whether one stage may be used: :accepted or the reason to abstain.
  def verdict(result, player_choice)
    return :player_abstained if player_choice.to_s == TrizMatrix::OTHER
    return :provider_failure unless result&.ok?
    return :tie if result.top_tie?
    return :model_abstained if result.top.first == TrizMatrix::OTHER
    return :low_confidence if result.top.last < CONFIDENCE_THRESHOLD

    :accepted
  end

  def penalty(probabilities, player_choice)
    table = probabilities.transform_keys(&:to_s)
    chosen = table.fetch(player_choice.to_s) { raise ArgumentError, "bilinmeyen aday: #{player_choice}" }
    ((table.values.max - chosen) * 100.0).clamp(0.0, 100.0)
  end

  # nil unless all stages produced a penalty: incomplete rounds are not scored.
  def total(penalties)
    return nil unless penalties.size == STAGE_COUNT && penalties.none?(&:nil?)

    (100.0 - (penalties.sum / STAGE_COUNT.to_f)).round.clamp(0, 100)
  end

  def level(score)
    LEVELS.find { |minimum, _| score >= minimum }&.last
  end
end
