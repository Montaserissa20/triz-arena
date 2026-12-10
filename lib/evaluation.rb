# frozen_string_literal: true

require_relative "case_library"

# Compares decisions with gold labels.
#
#   correct    final == gold (a Hiçbiri decision on a genuine Hiçbiri case counts)
#   incorrect  a concrete option that differs from gold
#   abstained  no decision (tie, error, invalid response) or Hiçbiri on an
#              answerable case
module Evaluation
  module_function

  def outcome(final, gold_answer)
    return :correct if final && final == gold_answer
    return :abstained if final.nil? || final == CaseLibrary::NONE

    :incorrect
  end

  def percentage(part, whole) = whole.zero? ? nil : (part * 100.0 / whole).round(2)

  # decisions respond to #case_id and #final; gold maps id => GoldLabel.
  def summarize(decisions, gold)
    counts = decisions.map { |d| outcome(d.final, gold.fetch(d.case_id).answer) }.tally
    total = decisions.size
    correct = counts.fetch(:correct, 0)
    incorrect = counts.fetch(:incorrect, 0)
    answered = correct + incorrect
    { total: total, correct: correct, incorrect: incorrect, abstained: counts.fetch(:abstained, 0),
      accuracy_pct: percentage(correct, total), answered_accuracy_pct: percentage(correct, answered),
      coverage_pct: percentage(answered, total) }
  end

  def mean(values) = values.empty? ? nil : values.sum.to_f / values.size

  # Sample standard deviation (n - 1); nil for fewer than two values.
  def stdev(values)
    return nil if values.size < 2

    average = mean(values)
    Math.sqrt(values.sum { |v| (v - average)**2 } / (values.size - 1))
  end
end
