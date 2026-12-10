# frozen_string_literal: true

require_relative "test_helper"

# Strategy policy tests with FAKE probabilities (Fakes::Decider).
class TestVoting < Minitest::Test
  IDS = %w[a b c d hicbiri].freeze

  def setup
    @set = CaseLibrary.load_cases
    @cases = @set.cases.first(3) # c01, c02, c03
  end

  def decider(model, answers, **options) = Fakes::Decider.new(model, answers, **options)

  def primary(answers, **options) = decider(DecisionClient::FLASH_MODEL, answers, **options)

  def secondary(answers, **options) = decider(DecisionClient::MODEL, answers, **options)

  def dist(favourite, top) = Fakes.dist(IDS, favourite, top)

  def adaptive(p, s, threshold: 0.80) = Voting::AdaptiveVoting.new(primary: p, secondary: s, threshold: threshold)

  def decisions(run) = run.decisions.to_h { |d| [d.case_id, d] }

  def test_combined_probability_is_the_equal_weight_average
    combined = Voting.combine({ "a" => 0.6, "b" => 0.3, "hicbiri" => 0.1 }, { "b" => 0.5, "a" => 0.2, "hicbiri" => 0.3 })

    assert_in_delta 0.4, combined["a"]
    assert_in_delta 0.4, combined["b"]
    assert_in_delta 0.2, combined["hicbiri"]
    assert_nil Voting.unique_top(combined), "tie must not be broken"
    assert_raises(ArgumentError) { Voting.combine({ "a" => 1.0 }, { "b" => 1.0 }) }
  end

  def test_ranking_ties_and_confidence
    assert_equal [["a", 0.4], ["b", 0.4], ["c", 0.2]], Voting.ranked({ "c" => 0.2, "b" => 0.4, "a" => 0.4 })
    assert_equal "b", Voting.unique_top({ "a" => 0.3, "b" => 0.7 })
    assert_in_delta 0.7, Voting.confidence({ "a" => 0.3, "b" => 0.7 })
  end

  def test_single_model_uses_only_the_primary
    p = primary({ "c01" => dist("c", 0.6), "c02" => dist("hicbiri", 0.5), "c03" => dist("a", 0.9) })
    s = secondary({})
    run = Voting::SingleModel.new(primary: p).run(@cases)
    d = decisions(run)

    assert_equal 1, p.batches.size
    assert_empty s.batches
    assert_equal "c", d["c01"].final
    assert_equal ["hicbiri", :primary_none], [d["c02"].final, d["c02"].reason]
    assert_equal 3, run.model_evaluations
    assert_equal 1, run.requests.size
  end

  def test_single_model_abstains_on_tie_and_failure_without_inventing
    tie = { "a" => 0.4, "b" => 0.4, "c" => 0.1, "d" => 0.05, "hicbiri" => 0.05 }
    run = Voting::SingleModel.new(primary: primary({ "c01" => tie, "c02" => :refusal, "c03" => :invalid_response })).run(@cases)
    d = decisions(run)

    assert_equal [nil, :tie], [d["c01"].final, d["c01"].reason]
    assert_equal [nil, :primary_failed], [d["c02"].final, d["c02"].reason]
    assert_empty d["c02"].primary.probabilities
    assert_nil d["c03"].final
  end

  def test_full_voting_always_consults_both_and_averages
    p = primary({ "c01" => { "a" => 0.5, "b" => 0.1, "c" => 0.3, "d" => 0.05, "hicbiri" => 0.05 },
                  "c02" => dist("b", 0.9), "c03" => dist("a", 0.95) })
    s = secondary({ "c01" => { "a" => 0.2, "b" => 0.1, "c" => 0.6, "d" => 0.05, "hicbiri" => 0.05 },
                    "c02" => dist("b", 0.9), "c03" => dist("a", 0.9) })
    run = Voting::FullVoting.new(primary: p, secondary: s).run(@cases)
    d = decisions(run)

    assert_equal [%w[c01 c02 c03]], s.batches.map(&:keys)
    assert_equal "c", d["c01"].final, "conflict resolved by the averaged distribution"
    assert_in_delta 0.45, d["c01"].combined["c"]
    assert_equal :voted, d["c01"].reason
    assert(run.decisions.all?(&:escalated))
    assert_equal 6, run.model_evaluations
    assert_equal 2, run.requests.size
  end

  def test_full_voting_abstentions
    p = primary({ "c01" => dist("hicbiri", 0.6), "c02" => dist("a", 0.6), "c03" => { "a" => 0.6, "b" => 0.2, "c" => 0.1, "d" => 0.05, "hicbiri" => 0.05 } })
    s = secondary({ "c01" => dist("a", 0.9), "c02" => dist("hicbiri", 0.6), "c03" => { "a" => 0.2, "b" => 0.6, "c" => 0.1, "d" => 0.05, "hicbiri" => 0.05 } })
    d = decisions(Voting::FullVoting.new(primary: p, secondary: s).run(@cases))

    assert_equal ["hicbiri", :primary_none], [d["c01"].final, d["c01"].reason]
    assert_equal ["hicbiri", :secondary_none], [d["c02"].final, d["c02"].reason]
    assert_equal [nil, :tie], [d["c03"].final, d["c03"].reason]
  end

  def test_full_voting_secondary_failure_and_primary_request_failure
    p = primary({ "c01" => dist("a", 0.9), "c02" => dist("a", 0.9), "c03" => dist("a", 0.9) })
    s = secondary({ "c01" => :refusal, "c02" => :invalid_response, "c03" => dist("a", 0.9) })
    d = decisions(Voting::FullVoting.new(primary: p, secondary: s).run(@cases))
    assert_equal [nil, nil, "a"], [d["c01"].final, d["c02"].final, d["c03"].final]
    assert_equal :secondary_failed, d["c01"].reason

    failing = primary({}, fail_on: [1])
    unused = secondary({})
    run = Voting::FullVoting.new(primary: failing, secondary: unused).run(@cases)
    assert_empty unused.batches, "no secondary request after a failed primary request"
    assert(run.decisions.all?(&:abstained?))
    assert_equal 1, run.failed_requests.size
  end

  def test_adaptive_high_confidence_uses_one_model
    p = primary({ "c01" => dist("c", 0.95), "c02" => dist("b", 0.85), "c03" => dist("a", 0.80) })
    s = secondary({})
    run = adaptive(p, s).run(@cases)

    assert_empty s.batches
    assert_equal %w[c b a], run.decisions.map(&:final)
    assert(run.decisions.all? { |d| d.reason == :primary_confident && d.invocations == 1 })
    assert_equal 0, run.escalations
    assert_equal 1, run.requests.size
  end

  def test_adaptive_escalates_only_uncertain_cases
    p = primary({ "c01" => dist("a", 0.55), "c02" => dist("b", 0.9),
                  "c03" => { "a" => 0.45, "b" => 0.45, "c" => 0.05, "d" => 0.03, "hicbiri" => 0.02 } })
    s = secondary({ "c01" => dist("c", 0.9), "c03" => dist("a", 0.7) })
    run = adaptive(p, s).run(@cases)
    d = decisions(run)

    assert_equal [%w[c01 c03]], s.batches.map(&:keys), "secondary batch holds only low-confidence or tied cases"
    assert_equal "c", d["c01"].final
    assert_in_delta (0.1125 + 0.9) / 2, d["c01"].combined["c"]
    assert_equal ["b", false], [d["c02"].final, d["c02"].escalated]
    assert_equal ["a", true], [d["c03"].final, d["c03"].escalated]
    assert_equal 5, run.model_evaluations
    assert_equal 2, run.escalations
  end

  def test_exact_threshold_boundary
    s = secondary({ "c01" => dist("b", 0.9) })
    accepted = adaptive(primary({ "c01" => dist("a", 0.80) }), s).run(@cases.first(1))
    escalated = adaptive(primary({ "c01" => dist("a", 0.7999) }), s).run(@cases.first(1))

    assert_equal ["a", false], [accepted.decisions[0].final, accepted.decisions[0].escalated]
    assert escalated.decisions[0].escalated
    assert_equal 1, s.batches.size
  end

  def test_threshold_is_configurable_and_validated
    p = primary({ "c01" => dist("a", 0.6) })
    s = secondary({ "c01" => dist("a", 0.6) })
    refute adaptive(p, s, threshold: 0.5).run(@cases.first(1)).decisions[0].escalated
    assert adaptive(p, s, threshold: 0.9).run(@cases.first(1)).decisions[0].escalated
    [1.5, -0.1, "0.8", nil].each do |bad|
      assert_raises(ArgumentError) { adaptive(p, s, threshold: bad) }
    end
  end

  def test_adaptive_hicbiri_and_failures
    p = primary({ "c01" => dist("hicbiri", 0.4), "c02" => dist("a", 0.5), "c03" => :refusal })
    s = secondary({ "c02" => :refusal })
    d = decisions(adaptive(p, s).run(@cases))

    assert_equal ["hicbiri", :primary_none, false], [d["c01"].final, d["c01"].reason, d["c01"].escalated]
    assert_equal [%w[c02]], s.batches.map(&:keys), "Hiçbiri and failed primaries are not escalated"
    assert_equal [nil, :secondary_failed], [d["c02"].final, d["c02"].reason]
    assert_equal [nil, :primary_failed], [d["c03"].final, d["c03"].reason]
  end

  def test_adaptive_secondary_hicbiri_tie_and_request_failure
    p = primary({ "c01" => dist("a", 0.5), "c02" => { "a" => 0.6, "b" => 0.2, "c" => 0.1, "d" => 0.05, "hicbiri" => 0.05 },
                  "c03" => dist("a", 0.5) })
    s = secondary({ "c01" => dist("hicbiri", 0.7), "c02" => { "a" => 0.2, "b" => 0.6, "c" => 0.1, "d" => 0.05, "hicbiri" => 0.05 },
                    "c03" => dist("a", 0.9) })
    d = decisions(adaptive(p, s).run(@cases))
    assert_equal ["hicbiri", :secondary_none], [d["c01"].final, d["c01"].reason]
    assert_equal [nil, :tie], [d["c02"].final, d["c02"].reason]
    assert_equal "a", d["c03"].final

    run = adaptive(primary({ "c01" => dist("a", 0.5) }), secondary({}, fail_on: [1])).run(@cases.first(1))
    assert_equal [nil, :secondary_failed], [run.decisions[0].final, run.decisions[0].reason]
    assert_equal 1, run.failed_requests.size
  end

  def test_questions_hold_code_and_options_only
    questions = Voting.questions_for(@cases)

    assert_equal %w[c01 c02 c03], questions.keys
    assert_includes questions["c01"][:instructions], @cases[0].code
    assert_equal @cases[0].candidates, questions["c01"][:candidates]
    assert_equal %i[instructions candidates], questions["c01"].keys
  end
end
