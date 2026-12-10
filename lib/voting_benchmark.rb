# frozen_string_literal: true

require "time"
require_relative "evaluation"
require_relative "voting"

# Repeated benchmark of the three strategies on the same cases.
#
# Every run evaluates all cases with all three strategies; the strategy order
# rotates between runs. Each strategy sends its own requests, so latencies are
# measured independently. The benchmark stops at the first request-level
# failure (HTTP error, 429, timeout, budget, cost lock) and keeps what it has.
class VotingBenchmark
  ORDERS = [%w[A B C], %w[B C A], %w[C A B]].freeze
  BLOCKING = %i[locked request_budget missing_credentials cost_unverified cost_violation payment_required
                rate_limited timeout connection unauthorized forbidden model_unavailable server_error
                bad_request http_error invalid_json invalid_response].freeze

  def initialize(case_set:, gold:, primary:, secondary:, threshold:, runs:, mode:,
                 clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                 pause_seconds: 0, sleeper: ->(seconds) { sleep(seconds) },
                 progress: ->(_message) {}, now: -> { Time.now.utc })
    raise ArgumentError, "koşu sayısı en az 1 olmalı" unless runs.is_a?(Integer) && runs.positive?

    @case_set = case_set
    @gold = gold
    @primary = primary
    @secondary = secondary
    @threshold = threshold
    @runs = runs
    @mode = mode
    @clock = clock
    @pause = pause_seconds
    @sleeper = sleeper
    @progress = progress
    @now = now
    @strategies = {
      "A" => Voting::SingleModel.new(primary: primary),
      "B" => Voting::FullVoting.new(primary: primary, secondary: secondary),
      "C" => Voting::AdaptiveVoting.new(primary: primary, secondary: secondary, threshold: threshold)
    }
  end

  def run
    report = { "meta" => meta, "runs" => [], "decisions" => [], "requests" => [] }
    stop = nil
    @runs.times do |index|
      @sleeper.call(@pause) if index.positive? && @pause.positive?
      stop = preflight
      break if stop

      stop = run_once(index, report)
      break if stop
    end
    finish(report, stop)
  end

  private

  def meta
    { "mode" => @mode.to_s, "started_at" => @now.call.iso8601, "runs_requested" => @runs,
      "threshold" => @threshold, "primary_model" => @primary.model, "secondary_model" => @secondary.model,
      "case_count" => @case_set.cases.size, "workloads" => @case_set.workloads,
      "ruby_version" => RUBY_VERSION, "confidence_definition" => "primary top probability",
      "latency_note" => "elapsed_ms: CLOCK_MONOTONIC wall time of the strategy; price checks excluded" }
  end

  # Price checks run before each run and outside the measured time.
  def preflight
    [@primary, @secondary].each do |client|
      failure = client.preflight(force: true)
      return failure.error_code if failure
    end
    nil
  end

  def run_once(index, report)
    run_id = "r#{index + 1}"
    order = ORDERS[index % ORDERS.size]
    order.each_with_index do |key, position|
      strategy = @strategies.fetch(key)
      started = @clock.call
      result = strategy.run(@case_set.cases)
      elapsed = ((@clock.call - started) * 1000.0).round(1)
      failure = blocking_error(result)
      report["runs"] << row(run_id, index, order, position, result, elapsed, failure)
      append_details(report, run_id, result)
      @progress.call("#{run_id} #{key} (#{strategy.name}): #{failure ? "HATA #{failure}" : "#{elapsed} ms"}")
      return failure if failure
    end
    nil
  end

  def blocking_error(result)
    failed = result.failed_requests.first
    return failed.error_code if failed

    result.decisions.flat_map { |d| [d.primary, d.secondary].compact }
          .detect { |r| !r.ok? && BLOCKING.include?(r.error_code) && r.latency_ms.nil? }&.error_code
  end

  def row(run_id, index, order, position, result, elapsed, failure)
    summary = Evaluation.summarize(result.decisions, @gold)
    total = summary.fetch(:total)
    costs = result.requests.map(&:cost)
    {
      "run_id" => run_id, "run_index" => index + 1, "order" => order.join(">"), "position" => position + 1,
      "strategy" => result.strategy, "strategy_name" => @strategies.fetch(result.strategy).name,
      "mode" => @mode.to_s, "status" => failure ? "failed" : "ok", "error" => failure&.to_s,
      "threshold" => @threshold, "primary_model" => @primary.model, "secondary_model" => @secondary.model,
      "total" => total, "correct" => summary.fetch(:correct), "incorrect" => summary.fetch(:incorrect),
      "abstained" => summary.fetch(:abstained), "accuracy_pct" => summary.fetch(:accuracy_pct),
      "answered_accuracy_pct" => summary.fetch(:answered_accuracy_pct), "coverage_pct" => summary.fetch(:coverage_pct),
      "elapsed_ms" => elapsed, "amortized_ms_per_case" => (elapsed / total).round(1),
      "inference_ms" => result.requests.sum(&:latency_ms).round(1),
      "requests" => result.requests.size, "failed_requests" => result.failed_requests.size,
      "model_case_evaluations" => result.model_evaluations, "escalations" => result.escalations,
      "escalation_rate_pct" => Evaluation.percentage(result.escalations, total),
      "input_tokens" => result.requests.sum { |r| r.input_tokens.to_i },
      "output_tokens" => result.requests.sum { |r| r.output_tokens.to_i },
      "reported_cost" => costs.compact.sum,
      "cost_reported" => !costs.empty? && costs.none?(&:nil?)
    }
  end

  def append_details(report, run_id, result)
    result.decisions.each do |d|
      gold = @gold.fetch(d.case_id).answer
      report["decisions"] << {
        "run_id" => run_id, "strategy" => d.strategy, "case_id" => d.case_id,
        "workload" => @case_set.fetch(d.case_id).workload, "final" => d.final, "gold" => gold,
        "outcome" => Evaluation.outcome(d.final, gold).to_s, "reason" => d.reason.to_s,
        "confidence" => d.confidence&.round(4), "escalated" => d.escalated,
        "primary" => distribution(d.primary), "secondary" => distribution(d.secondary),
        "combined" => d.combined&.transform_values { |p| p.round(4) },
        "errors" => [d.primary, d.secondary].compact.reject(&:ok?).map { |r| r.error_code.to_s }
      }
    end
    result.requests.each do |r|
      report["requests"] << { "run_id" => run_id, "strategy" => result.strategy }.merge(r.to_h.transform_keys(&:to_s))
                                                                                .transform_values { |v| v.is_a?(Symbol) ? v.to_s : v }
    end
  end

  def distribution(result)
    result&.ok? ? result.probabilities.transform_values { |p| p.round(4) } : nil
  end

  def finish(report, stop)
    complete = report["runs"].group_by { |r| r["run_id"] }
                             .count { |_, rows| rows.size == 3 && rows.all? { |r| r["status"] == "ok" } }
    report["meta"].merge!("finished_at" => @now.call.iso8601, "runs_completed" => complete,
                          "status" => complete == @runs ? "complete" : "incomplete", "stop_reason" => stop&.to_s,
                          "inference_requests" => report["requests"].size)
    report
  end
end
