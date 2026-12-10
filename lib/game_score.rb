# frozen_string_literal: true

require_relative "evaluation"

# Score keeping for game mode.
#
#   correct player answer  +10 points
#   wrong player answer     5 penalty points
#   score = 10 * correct - penalty
class GameScore
  CORRECT_POINTS = 10
  WRONG_PENALTY = 5
  STREAK = 3
  BADGES = {
    first_correct: "İlk Doğru — ilk doğru tahmin",
    streak: "Seri Ustası — art arda #{STREAK} doğru",
    beat_model: "Modeli Geçen — model yanılır veya çekimser kalırken doğru bilmek",
    none_detective: "Hiçbiri Dedektifi — gerçek bir Hiçbiri vakasını doğru bilmek"
  }.freeze

  attr_reader :player_correct, :player_incorrect, :penalty, :model_outcomes, :latencies, :badges

  def initialize
    @player_correct = 0
    @player_incorrect = 0
    @penalty = 0
    @streak = 0
    @model_outcomes = []
    @latencies = []
    @badges = []
  end

  def rounds = @player_correct + @player_incorrect

  def score = (@player_correct * CORRECT_POINTS) - @penalty

  def player_accuracy = Evaluation.percentage(@player_correct, rounds)

  def model_accuracy = Evaluation.percentage(@model_outcomes.count(:correct), @model_outcomes.size)

  # Returns the badges earned in this round.
  def record(player:, model:, gold:, latency_ms: nil)
    player_ok = player == gold
    model_outcome = Evaluation.outcome(model, gold)
    @model_outcomes << model_outcome
    @latencies << latency_ms if latency_ms
    if player_ok
      @player_correct += 1
      @streak += 1
    else
      @player_incorrect += 1
      @penalty += WRONG_PENALTY
      @streak = 0
    end
    earned = []
    earned << :first_correct if player_ok && @player_correct == 1
    earned << :streak if @streak == STREAK
    earned << :beat_model if player_ok && model_outcome != :correct
    earned << :none_detective if player_ok && gold == CaseLibrary::NONE
    earned -= @badges
    @badges.concat(earned)
    earned
  end
end
