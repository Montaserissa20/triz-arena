# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"

class TestVotingApp < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  def setup
    @set = CaseLibrary.load_cases
    @gold = CaseLibrary.load_gold(@set)
  end

  # FAKE models: primary 0.95 on gold for c01, 0.5 on a wrong option for
  # every other case; secondary 0.9 on gold.
  def deciders(primary_options: {})
    primary = @set.cases.to_h do |c|
      gold = @gold.fetch(c.id).answer
      wrong = (c.option_ids - [gold, "hicbiri"]).first
      [c.id, c.id == "c01" ? Fakes.dist(c.option_ids, gold, 0.95) : Fakes.dist(c.option_ids, wrong, 0.5)]
    end
    secondary = @set.cases.to_h { |c| [c.id, Fakes.dist(c.option_ids, @gold.fetch(c.id).answer, 0.9)] }
    [Fakes::Decider.new(DecisionClient::FLASH_MODEL, primary, **primary_options),
     Fakes::Decider.new(DecisionClient::MODEL, secondary)]
  end

  def app(lines, primary: nil, secondary: nil, input: nil, output: StringIO.new, **options)
    primary, secondary = deciders unless primary
    input ||= StringIO.new(lines.map { |l| "#{l}\n" }.join)
    VotingApp.new(case_set: @set, gold: @gold, primary: primary, secondary: secondary, threshold: 0.8,
                  input: input, output: output, clock: Fakes.stepping_clock(0.01), random: Random.new(1),
                  pause_seconds: 0, **options)
  end

  def play(lines, **options)
    output = StringIO.new
    subject = app(lines, output: output, **options)
    subject.run
    [output.string, subject]
  end

  def test_live_decision_screen_for_a_confident_case
    primary, secondary = deciders
    text, = play(%w[1 1 6], primary: primary, secondary: secondary)

    ["p [1, 2, 3, 4].select(&:even?).map { it * 10 }", "[hicbiri] Hiçbiri", DecisionClient::FLASH_MODEL,
     "Birincil dağılım", "Birincil güven (en yüksek olasılık): 0.950 | Eşik: 0.80",
     "İkinci görüş gerekli mi? Hayır", "Nihai karar: [c]", "Doğru cevap (karardan sonra açıklandı): [c]",
     "Sonuç: DOĞRU", "Karar gecikmesi (CLOCK_MONOTONIC, uçtan uca)", "Model çağrısı sayısı: 1"].each do |expected|
      assert_includes text, expected
    end
    assert_empty secondary.batches
    assert_operator text.index("Nihai karar"), :<, text.index("Doğru cevap")
  end

  def test_live_decision_screen_for_an_escalated_case
    primary, secondary = deciders
    text, = play(%w[1 2 6], primary: primary, secondary: secondary)

    ["İkinci görüş gerekli mi? Evet", "İkincil dağılım", "Birleşik dağılım", "Model çağrısı sayısı: 2", "Sonuç: DOĞRU"].each do |expected|
      assert_includes text, expected
    end
    assert_equal [["c02"]], secondary.batches.map(&:keys)
  end

  def test_three_strategy_comparison_uses_two_calls
    primary, secondary = deciders
    text, = play(%w[2 2 6], primary: primary, secondary: secondary)

    assert_equal 1, primary.batches.size
    assert_equal 1, secondary.batches.size
    assert_match(/\| A +\| Tek model +\| a +\| YANLIŞ/, text)
    assert_match(/\| B +\| Tam çoklu oylama +\| b +\| DOĞRU +\| 2/, text)
    assert_match(/\| C +\| Uyarlanabilir oylama +\| b +\| DOĞRU +\| 2/, text)
  end

  def test_invalid_input_is_reprompted_and_quit_works
    text, = play(["abc", "0", "99", "1", "x", "31", "1", "q"])

    assert_equal 5, text.scan("Geçersiz seçim").size
    assert_includes text, "Görüşmek üzere!"
    assert_includes play([]).first, "Görüşmek üzere!"
  end

  def test_game_mode_scores_and_badges
    # Random.new(1) order; answer the gold for the first case, then a wrong one.
    first = @set.cases.shuffle(random: Random.new(1)).first(2)
    right = first[0].option_ids.index(@gold.fetch(first[0].id).answer) + 1
    wrong = first[1].option_ids.index((first[1].option_ids - [@gold.fetch(first[1].id).answer]).first) + 1
    text, subject = play(["4", right.to_s, "1", wrong.to_s, "2", "6"])

    score = subject.score
    assert_equal [1, 1, 5, 5], [score.player_correct, score.player_incorrect, score.penalty, score.score]
    assert_includes text, "Yeni rozet: İlk Doğru"
    assert_includes text, "OYUN ÖZETİ"
    assert_includes text, "Model doğruluğu %"
  end

  def test_game_request_starts_before_the_answer_and_ignores_it
    primary, secondary = deciders
    started = Queue.new
    original = primary.method(:decide_batch)
    primary.define_singleton_method(:decide_batch) do |**kwargs|
      started << true
      original.call(**kwargs)
    end
    seen = []
    lines = %w[4 1 2 6]
    output = StringIO.new
    input = Object.new
    input.define_singleton_method(:gets) do
      if lines.size == 3 # the prediction prompt
        seen << (started.pop(timeout: 2) == true)
        seen << !output.string.include?("Modelin cevabı")
      end
      "#{lines.shift}\n"
    end
    app([], primary: primary, secondary: secondary, input: input, output: output).run

    assert_equal [true, true], seen
    other_primary, other_secondary = deciders
    play(%w[4 2 2 6], primary: other_primary, secondary: other_secondary)
    assert_equal primary.batches, other_primary.batches, "the request does not depend on the player's answer"
  end

  def test_game_score_rules
    score = GameScore.new
    assert_equal [:first_correct], score.record(player: "a", model: "a", gold: "a")
    assert_equal %i[beat_model none_detective], score.record(player: "hicbiri", model: nil, gold: "hicbiri")
    assert_equal [:streak], score.record(player: "b", model: "b", gold: "b")
    assert_empty score.record(player: "a", model: "b", gold: "b")
    assert_equal [3, 1, 5, 25], [score.player_correct, score.player_incorrect, score.penalty, score.score]
    assert_in_delta 75.0, score.player_accuracy
    assert_in_delta 75.0, score.model_accuracy
  end

  def test_results_menu_and_simulated_benchmark_refusal
    Dir.mktmpdir do |dir|
      text, = play(%w[5 6], results_dir: dir)
      assert_includes text, "Henüz ölçüm yok"

      primary, secondary = deciders
      report = VotingBenchmark.new(case_set: @set, gold: @gold, primary: primary, secondary: secondary, threshold: 0.8,
                                   runs: 1, mode: :offline, clock: Fakes.stepping_clock).run
      ResultStore.write(report, dir)
      text, = play(%w[5 6], results_dir: dir)
      assert_includes text, "Benchmark özeti"
    end
    text, = play(%w[3 6], simulated: true)
    assert_includes text, "Benchmark yalnızca canlı modda"
  end

  def test_benchmark_refuses_when_shared_budget_is_too_small
    primary, secondary = deciders
    Dir.mktmpdir do |dir|
      text, = play(%w[3 e 6], primary: primary, secondary: secondary, guard: RequestGuard.new(limit: 10), results_dir: dir)

      assert_includes text, "Ortak istek bütçesi yetersiz"
      assert_empty primary.batches
    end
  end

  def test_benchmark_from_menu_writes_results
    Dir.mktmpdir do |dir|
      text, = play(%w[3 e 6], results_dir: dir)

      assert_includes text, "Durum: complete (5/5 koşu)"
      assert File.exist?(File.join(dir, "SUMMARY.md"))
    end
  end

  def run_cli(*args)
    env = { "triz-arena" => nil, "NO_COLOR" => "1" }
    Open3.capture3(env, RbConfig.ruby, File.join(ROOT, "uygulama.rb"), *args, stdin_data: "", chdir: ROOT)
  end

  def test_entry_point_offline_demo_and_arguments
    out, _err, status = run_cli("--demo-offline", "--plain")
    assert status.success?
    assert_includes out, VotingReport::SIMULATION_BANNER
    assert_includes out, "Gecikme: simülasyon (ölçülmedi)"
    refute_includes out, "Karar gecikmesi"

    _out, err, status = run_cli("--runs", "0", "--benchmark-live")
    assert_equal 2, status.exitstatus
    assert_includes err, "--runs"

    out, _err, status = run_cli("--demo-live", "--case", "c01", "--plain")
    assert status.success?
    assert_includes out, "ortam değişkeni tanımlı değil"
    assert_includes out, "Gönderilen HTTP çıkarım isteği: 0"
  end
end
