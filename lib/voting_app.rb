# frozen_string_literal: true

require "json"
require_relative "case_library"
require_relative "fixture_client"
require_relative "game_score"
require_relative "prompt"
require_relative "result_store"
require_relative "voting"
require_relative "voting_benchmark"
require_relative "voting_report"

# Turkish CLI for the adaptive multi-model voting extension (uygulama.rb).
class VotingApp
  REQUESTS_PER_RUN = 5 # A: 1, B: 2, C: at most 2

  def initialize(case_set:, gold:, primary:, secondary:, threshold:, input: $stdin, output: $stdout, color: false,
                 simulated: false, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                 results_dir: ResultStore::DEFAULT_DIR, random: Random.new, pause_seconds: 3.0, guard: nil)
    @case_set = case_set
    @gold = gold
    @primary = primary
    @secondary = secondary
    @threshold = threshold
    @simulated = simulated
    @clock = clock
    @results_dir = results_dir
    @random = random
    @pause = pause_seconds
    @guard = guard
    @out = output
    @prompt = Prompt.new(input, output)
    @view = VotingReport.new(output, color: color)
    @adaptive = Voting::AdaptiveVoting.new(primary: primary, secondary: secondary, threshold: threshold)
    @score = GameScore.new
  end

  attr_reader :score

  def run
    banner
    loop do
      @view.menu
      case @prompt.number(6)
      when 1 then live_decision(pick_case)
      when 2 then compare(pick_case)
      when 3 then confirm_benchmark
      when 4 then game
      when 5 then show_results
      when 6 then break
      end
    end
    goodbye
  rescue Prompt::Quit, Interrupt
    goodbye
  end

  # Non-interactive demonstration on the given case ids.
  def demo(case_ids, compare_strategies: @simulated)
    banner
    case_ids.each do |id|
      ruby_case = @case_set.fetch(id)
      live_decision(ruby_case)
      compare(ruby_case) if compare_strategies
    end
    goodbye
  end

  def live_decision(ruby_case)
    @view.case_screen(ruby_case, @case_set.workloads)
    run, elapsed = timed_adaptive(ruby_case)
    @view.decision_screen(ruby_case, run.decisions.first, run, elapsed, @gold.fetch(ruby_case.id),
                          threshold: @threshold, simulated: @simulated)
  end

  # Strategies A, B and C derived from one primary and one secondary call.
  def compare(ruby_case)
    questions = Voting.questions_for([ruby_case])
    first = @primary.decide_batch(state: Voting::STATE, questions: questions)
    second = first.request&.ok? ? @secondary.decide_batch(state: Voting::STATE, questions: questions) : nil
    primary = ReplayClient.new(model: @primary.model, batch: first)
    secondary = ReplayClient.new(model: @secondary.model, batch: second)
    strategies = [Voting::SingleModel.new(primary: primary),
                  Voting::FullVoting.new(primary: primary, secondary: secondary),
                  Voting::AdaptiveVoting.new(primary: primary, secondary: secondary, threshold: @threshold)]
    rows = strategies.map do |strategy|
      run = strategy.run([ruby_case])
      latencies = run.requests.map(&:latency_ms)
      [strategy, run.decisions.first, latencies.all? ? latencies.sum.round(1) : nil]
    end
    @view.comparison(ruby_case, rows, @gold.fetch(ruby_case.id), simulated: @simulated)
  end

  def benchmark(runs)
    if @simulated
      @view.puts "Benchmark yalnızca canlı modda çalışır; çevrimdışı fikstürler ölçüm değildir."
      return nil
    end
    needed = runs * REQUESTS_PER_RUN
    remaining = @guard&.remaining
    if remaining && remaining < needed
      @view.puts "Ortak istek bütçesi yetersiz: #{remaining} kaldı, en fazla #{needed} gerekebilir. Benchmark başlatılmadı."
      return nil
    end

    @view.heading("BENCHMARK (#{runs} koşu x 3 strateji x #{@case_set.cases.size} vaka)")
    report = VotingBenchmark.new(case_set: @case_set, gold: @gold, primary: @primary, secondary: @secondary,
                                 threshold: @threshold, runs: runs, mode: :live, clock: @clock,
                                 pause_seconds: @pause, progress: ->(line) { @view.puts(line) }).run
    paths = ResultStore.write(report, @results_dir)
    @view.puts
    @view.puts "Durum: #{report.dig('meta', 'status')} (#{report.dig('meta', 'runs_completed')}/#{runs} koşu), " \
               "HTTP çıkarım isteği: #{report.dig('meta', 'inference_requests')}"
    @view.puts "Durma nedeni: #{report.dig('meta', 'stop_reason')}" if report.dig("meta", "stop_reason")
    paths.each_value { |path| @view.puts "Yazıldı: #{path}" }
    report
  end

  def show_results
    path = File.join(@results_dir, ResultStore::JSON_FILE)
    unless File.exist?(path)
      @view.puts "Henüz ölçüm yok. Önce benchmark çalıştırın: ruby uygulama.rb --benchmark-live --runs 5"
      return
    end
    @view.puts ResultStore.summary(JSON.parse(File.read(path, encoding: "UTF-8")))
  end

  def game
    @view.game_rules
    @case_set.cases.shuffle(random: @random).each do |ruby_case|
      # The model request starts before the player is asked; it only sees the case.
      pending = Thread.new { timed_adaptive(ruby_case) }
      @view.case_screen(ruby_case, @case_set.workloads)
      player = ruby_case.option_ids.fetch(@prompt.number(ruby_case.options.size, "Tahmininiz") - 1)
      @view.puts "Tahmininiz kilitlendi. Model kararı bekleniyor..."
      run, elapsed = pending.value
      decision = run.decisions.first
      gold = @gold.fetch(ruby_case.id)
      earned = @score.record(player: player, model: decision.final, gold: gold.answer,
                             latency_ms: @simulated ? nil : elapsed)
      @view.game_round(ruby_case, player, decision, gold, elapsed, earned, simulated: @simulated)
      @view.puts "1) Sonraki vaka  2) Oyunu bitir"
      break if @prompt.number(2) == 2
    end
    @view.game_summary(@score)
  end

  private

  def banner
    @view.banner(primary: @primary.model, secondary: @secondary.model, threshold: @threshold, simulated: @simulated)
  end

  def goodbye
    @view.puts
    @view.puts "Gönderilen HTTP çıkarım isteği: #{@guard.count}#{@guard.limit ? " / #{@guard.limit}" : ''}" if @guard
    @view.puts "Görüşmek üzere!"
  end

  def pick_case
    @view.heading("VAKA SEÇİMİ")
    @view.case_list(@case_set)
    @case_set.cases.fetch(@prompt.number(@case_set.cases.size, "Vaka") - 1)
  end

  def confirm_benchmark
    question = "En fazla #{5 * REQUESTS_PER_RUN} ücretsiz istek gönderilecek. Devam edilsin mi?"
    benchmark(5) if @simulated || @prompt.yes?(question)
  end

  # Price checks (cached) run before the timer, so latency covers inference only.
  def timed_adaptive(ruby_case)
    [@primary, @secondary].each(&:preflight)
    started = @clock.call
    run = @adaptive.run([ruby_case])
    [run, ((@clock.call - started) * 1000.0).round(1)]
  end
end
