# frozen_string_literal: true

require_relative "test_helper"

class TestScoring < Minitest::Test
  PROBABILITIES = { "a" => 0.6, "b" => 0.3, "other" => 0.1 }.freeze

  def result(probabilities)
    DecisionResult.success(probabilities: probabilities, latency_ms: 1.0,
                           choice: probabilities.max_by { |_, v| v }.first)
  end

  def test_penalty_formula
    assert_in_delta 0.0, Scoring.penalty(PROBABILITIES, "a")
    assert_in_delta 30.0, Scoring.penalty(PROBABILITIES, :b)
    assert_in_delta 50.0, Scoring.penalty(PROBABILITIES, "other")
  end

  def test_penalty_rejects_unknown_candidate
    assert_raises(ArgumentError) { Scoring.penalty(PROBABILITIES, "z") }
  end

  def test_total_example_from_readme
    assert_equal 83, Scoring.total([0.0, 30.0, 20.0])
  end

  def test_score_boundaries
    assert_equal 100, Scoring.total([0.0, 0.0, 0.0])
    assert_equal 0, Scoring.total([100.0, 100.0, 100.0])
  end

  def test_incomplete_rounds_have_no_total
    assert_nil Scoring.total([])
    assert_nil Scoring.total([0.0, 0.0])
    assert_nil Scoring.total([0.0, nil, 0.0])
  end

  def test_levels
    assert_equal "TRIZ Ustası", Scoring.level(90)
    assert_equal "Yenilikçi Mühendis", Scoring.level(89)
    assert_equal "Problem Çözücü", Scoring.level(50)
    assert_equal "TRIZ Çırağı", Scoring.level(0)
  end

  def test_ranking_and_ties
    ranked = result({ "c" => 0.2, "b" => 0.4, "a" => 0.4 })

    assert_equal %w[a b c], ranked.ranked.map(&:first)
    assert_equal ["a", 0.4], ranked.top
    assert_equal ["b", 0.4], ranked.second
    assert ranked.top_tie?
    assert_equal :tie, Scoring.verdict(ranked, "a")
  end

  def test_verdicts
    assert_equal :accepted, Scoring.verdict(result(PROBABILITIES), "b")
    assert_equal :player_abstained, Scoring.verdict(result(PROBABILITIES), "other")
    assert_equal :provider_failure, Scoring.verdict(DecisionResult.failure(:timeout, "x"), "a")
    assert_equal :provider_failure, Scoring.verdict(nil, "a")
    assert_equal :model_abstained, Scoring.verdict(result({ "other" => 0.8, "a" => 0.2 }), "a")
  end

  def test_confidence_threshold_boundary
    low = result({ "a" => 0.39, "b" => 0.31, "other" => 0.30 })
    edge = result({ "a" => 0.40, "b" => 0.35, "other" => 0.25 })

    assert_equal :low_confidence, Scoring.verdict(low, "a")
    assert_equal :accepted, Scoring.verdict(edge, "a")
  end
end
