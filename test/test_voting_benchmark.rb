# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

class TestVotingBenchmark < Minitest::Test
  def setup
    @set = CaseLibrary.load_cases
    @gold = CaseLibrary.load_gold(@set)
  end

  # FAKE models: primary is right with 0.9 on even cases, unsure (0.5) on odd
  # ones; secondary always puts 0.9 on the gold answer.
  def fakes(primary_options: {}, secondary_options: {})
    gold = @gold
    primary_default = lambda do |ids, id|
      n = id.delete_prefix("c").to_i
      Fakes.dist(ids, n.even? ? gold.fetch(id).answer : ids.first, n.even? ? 0.9 : 0.5)
    end
    primary_answers = @set.cases.to_h { |c| [c.id, primary_default.call(c.option_ids, c.id)] }
    secondary_answers = @set.cases.to_h { |c| [c.id, Fakes.dist(c.option_ids, gold.fetch(c.id).answer, 0.9)] }
    [Fakes::Decider.new(DecisionClient::FLASH_MODEL, primary_answers, **primary_options),
     Fakes::Decider.new(DecisionClient::MODEL, secondary_answers, **secondary_options)]
  end

  def benchmark(primary, secondary, runs: 5, sleeper: ->(_) {})
    VotingBenchmark.new(case_set: @set, gold: @gold, primary: primary, secondary: secondary, threshold: 0.8,
                        runs: runs, mode: :offline, clock: Fakes.stepping_clock(0.1), pause_seconds: 2,
                        sleeper: sleeper, now: -> { Time.utc(2026, 12, 10, 12) })
  end

  def test_outcome_rules
    assert_equal :correct, Evaluation.outcome("a", "a")
    assert_equal :correct, Evaluation.outcome("hicbiri", "hicbiri")
    assert_equal :abstained, Evaluation.outcome("hicbiri", "a")
    assert_equal :abstained, Evaluation.outcome(nil, "hicbiri"), "an error is never a correct Hiçbiri"
    assert_equal :incorrect, Evaluation.outcome("b", "a")
    assert_equal :incorrect, Evaluation.outcome("b", "hicbiri")
  end

  def test_summary_percentages
    decision = Data.define(:case_id, :final)
    gold = { "x1" => "a", "x2" => "b", "x3" => "hicbiri", "x4" => "a" }.transform_values { |a| CaseLibrary::GoldLabel.new(answer: a, explanation: "-") }
    summary = Evaluation.summarize([decision.new("x1", "a"), decision.new("x2", "a"), decision.new("x3", "hicbiri"),
                                    decision.new("x4", nil)], gold)

    assert_equal({ total: 4, correct: 2, incorrect: 1, abstained: 1, accuracy_pct: 50.0,
                   answered_accuracy_pct: 66.67, coverage_pct: 75.0 }, summary)
    assert_nil Evaluation.summarize([decision.new("x4", nil)], gold)[:answered_accuracy_pct]
    assert_in_delta 2.0, Evaluation.mean([1, 2, 3])
    assert_in_delta 1.0, Evaluation.stdev([1, 2, 3])
    assert_nil Evaluation.stdev([1])
  end

  def test_five_runs_same_cases_rotated_order_and_metrics
    primary, secondary = fakes
    pauses = []
    report = benchmark(primary, secondary, sleeper: ->(s) { pauses << s }).run
    runs = report["runs"]

    assert_equal "complete", report.dig("meta", "status")
    assert_equal 15, runs.size
    assert_equal [2, 2, 2, 2], pauses
    assert_equal %w[A>B>C B>C>A C>A>B A>B>C B>C>A], runs.group_by { |r| r["run_id"] }.values.map { |g| g.first["order"] }
    assert_equal %w[A B C B C A C A B A B C B C A], runs.map { |r| r["strategy"] }
    assert(runs.all? { |r| r["total"] == 30 })
    # every strategy saw the same 30 cases in every run
    report["decisions"].group_by { |d| [d["run_id"], d["strategy"]] }.each_value do |group|
      assert_equal @set.cases.map(&:id).sort, group.map { |d| d["case_id"] }.sort
    end

    by = runs.group_by { |r| r["strategy"] }.transform_values(&:first)
    assert_equal [1, 30, 0], by["A"].values_at("requests", "model_case_evaluations", "escalations")
    assert_equal [2, 60, 30], by["B"].values_at("requests", "model_case_evaluations", "escalations")
    assert_equal [2, 45, 15, 50.0], by["C"].values_at("requests", "model_case_evaluations", "escalations", "escalation_rate_pct")
    assert_equal 15, primary.batches.size
    # B sends all 30 cases to the secondary model; C sends only the 15 uncertain (odd) ones.
    assert_equal({ 30 => 5, 15 => 5 }, secondary.batches.map(&:size).tally)
    secondary.batches.select { |q| q.size == 15 }.each do |q|
      assert(q.keys.all? { |id| id.delete_prefix("c").to_i.odd? })
    end
    assert_in_delta 100.0, by["C"]["accuracy_pct"]
    assert_operator by["A"]["accuracy_pct"], :<, 100.0
    assert_in_delta 100.0, by["A"]["elapsed_ms"], 0.01
    assert_in_delta 3.3, by["A"]["amortized_ms_per_case"]
    assert_equal 3000, by["A"]["input_tokens"]
    assert by["A"]["cost_reported"]
  end

  def test_rate_limit_stops_and_keeps_partial_evidence
    primary, secondary = fakes(secondary_options: { fail_on: [3] })
    report = benchmark(primary, secondary).run

    assert_equal "incomplete", report.dig("meta", "status")
    assert_equal "rate_limited", report.dig("meta", "stop_reason")
    assert_equal 1, report.dig("meta", "runs_completed")
    assert_equal "failed", report["runs"].last["status"]
    assert_equal 3, secondary.batches.size, "no request after the 429"
    # run 1 (A, B, C) plus strategy B of run 2, which hit the 429
    assert_equal %w[A B C B], report["runs"].map { |r| r["strategy"] }
  end

  def test_preflight_failure_sends_nothing
    primary, secondary = fakes(primary_options: { preflight_error: :cost_unverified })
    report = benchmark(primary, secondary).run

    assert_empty report["runs"]
    assert_empty primary.batches
    assert_equal "cost_unverified", report.dig("meta", "stop_reason")
  end

  def test_exports_and_summary_are_generated_from_files
    primary, secondary = fakes
    report = benchmark(primary, secondary, runs: 2).run
    Dir.mktmpdir do |dir|
      paths = ResultStore.write(report, dir)
      json = JSON.parse(File.read(paths[:json]))
      csv = File.read(paths[:csv]).lines

      assert_equal 6, json["runs"].size
      assert_equal 2 * 3 * 30, json["decisions"].size
      assert_equal 7, csv.size
      assert csv.first.start_with?("run_id,run_index,order")
      summary = File.read(paths[:summary])
      ["ÇEVRİMDIŞI SİMÜLASYON", "| A → B |", "| B → C |", "| A → C |", "SİMÜLE maliyet", "| c30 |"].each do |text|
        assert_includes summary, text
      end
      json["meta"]["primary_model"] = "edited-in-file"
      assert_includes ResultStore.summary(json), "edited-in-file"
    end
  end

  def test_csv_quoting
    assert_equal '"a,b"', ResultStore.csv_cell("a,b")
    assert_equal '"say ""hi"""', ResultStore.csv_cell('say "hi"')
    assert_equal "", ResultStore.csv_cell(nil)
    assert_equal "", ResultStore.csv([])
  end

  def test_requests_never_contain_gold_explanations
    primary, secondary = fakes
    benchmark(primary, secondary, runs: 1).run
    sent = JSON.generate(primary.batches + secondary.batches + primary.states)

    @gold.each_value { |label| refute_includes sent, label.explanation }
  end
end
