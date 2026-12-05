# frozen_string_literal: true

require_relative "test_helper"

class TestGame < Minitest::Test
  # Model always favours the first candidate, so choosing "1" costs nothing.
  def agreeing_client
    Fakes::Client.new { |candidates, _| Fakes.result(candidates) }
  end

  def play(lines, client: agreeing_client, color: false)
    output = StringIO.new
    game = Game.new(client: client, input: StringIO.new(lines.map { |l| "#{l}\n" }.join),
                    output: output, color: color)
    game.run
    [output.string, game.stats, client]
  end

  def test_complete_cli_flow
    text, stats, client = play(["1", "Uygulamam çok yavaş.", "1", "1", "1", "4"])

    assert_equal [100], stats[:scores]
    assert_equal 3, client.calls.size
    ["TRIZ ARENA RAPORU", "Uygulamam çok yavaş.", "Performans ve hız", "Bellek ve kaynak",
     "Sınırlı önbellekleme", "En yüksek olasılık", "İkinci olasılık", "Toplam puan : 100/100",
     "TRIZ Ustası", "Ortalama: 120.0 ms", "5-11 sn", "41.7x - 91.7x", "Görüşmek üzere!"].each do |expected|
      assert_includes text, expected
    end
    refute_includes text, "\e["
  end

  def test_color_output_is_optional
    text, = play(["4"], color: true)

    assert_includes text, "\e["
  end

  def test_disagreement_is_penalised
    text, stats, = play(["2", "1", "2", "2", "2", "4"])
    # each stage: (0.7 - 0.3 / (n - 1)) * 100 with n = 6, 5, 4
    assert_equal [Scoring.total([64.0, 62.5, 60.0])], stats[:scores]
    assert_includes text, "Ceza puanı : 64.0"
  end

  def test_multiple_rounds_and_cumulative_statistics
    text, stats, = play(["2", "1", "1", "1", "1", "2", "3", "1", "1", "1", "3", "4"])

    assert_equal 2, stats[:rounds]
    assert_equal [100, 100], stats[:scores]
    assert_equal 6, stats[:latencies].size
    assert_includes text, "TOPLAM İSTATİSTİKLER"
  end

  def test_invalid_input_is_reprompted
    text, stats, = play(["abc", "9", "1", "", "   ", "12345", "Uygulamam çok yavaş.", "0", "1", "1", "1", "4"])

    assert_includes text, "Geçersiz seçim"
    assert_includes text, "Geçersiz giriş"
    assert_equal [100], stats[:scores]
  end

  def test_intent_validation
    assert_nil Game.clean_intent(nil)
    assert_nil Game.clean_intent("")
    assert_nil Game.clean_intent("!!!!!!!!")
    assert_nil Game.clean_intent("a" * 501)
    assert_nil Game.clean_intent("\xff\xfe".dup.force_encoding(Encoding::UTF_8))
    assert_equal "Çok yavaş", Game.clean_intent("  Çok\t\tyavaş\n")
  end

  def test_quit_and_end_of_input_exit_cleanly
    assert_includes play(["q"]).first, "Görüşmek üzere!"
    text, stats, = play(["1"])
    assert_includes text, "Görüşmek üzere!"
    assert_equal 0, stats[:rounds]
  end

  def test_provider_failure_is_not_scored_and_retry_is_manual
    client = Fakes::Client.new { |_, _| DecisionResult.failure(:rate_limited, "Sınır aşıldı.") }
    text, stats, = play(["2", "1", "1", "3", "4"], client: client)

    assert_equal 1, client.calls.size
    assert_equal 1, stats[:rounds]
    assert_empty stats[:scores]
    assert_includes text, "TUR TAMAMLANAMADI"
    assert_includes text, "Olasılık üretilmedi."
    assert_includes text, "Ceza puanı : uygulanmadı"
    refute_includes text, "Toplam puan"
    refute_includes text, "%"
  end

  def test_manual_retry_and_scenario_revision
    client = Fakes::Client.new do |candidates, call|
      call < 3 ? DecisionResult.failure(:timeout, "Zaman aşımı.") : Fakes.result(candidates)
    end
    _, stats, = play(["2", "1", "1", "1", "1", "2", "Yeni senaryom: bellek sızıntısı", "1", "1", "1", "4"],
                     client: client)

    assert_equal 3, stats[:rounds]
    assert_equal [100], stats[:scores]
    assert_equal "Yeni senaryom: bellek sızıntısı", client.calls.last[:state][:problem_statement]
  end

  def test_late_failure_removes_earlier_penalties
    client = Fakes::Client.new do |candidates, call|
      call == 3 ? DecisionResult.failure(:server_error, "Hata.") : Fakes.result(candidates)
    end
    text, stats, = play(["2", "1", "2", "2", "1", "3", "4"], client: client)

    assert_empty stats[:scores]
    refute_match(/Ceza puanı : \d/, text)
  end

  def test_model_other_and_low_confidence_stop_the_round
    { ->(c) { Fakes.result(c, favourite: "other") } => "Model 'Diğer / hiçbiri' seçti",
      ->(c) { Fakes.result(c, top: 0.3) } => "güven eşiğin altında" }.each do |responder, message|
      client = Fakes::Client.new { |candidates, _| responder.call(candidates) }
      text, stats, = play(["2", "1", "1", "3", "4"], client: client)

      assert_equal 1, client.calls.size
      assert_empty stats[:scores]
      assert_includes text, message
    end
  end

  def test_player_other_skips_matrix_lookup_at_every_stage
    { ["6"] => 1, ["1", "5"] => 2, ["1", "1", "4"] => 3 }.each do |choices, calls|
      text, stats, client = play(["2", "1", *choices, "3", "4"])

      assert_equal calls, client.calls.size
      assert_empty stats[:scores]
      assert_includes text, "Oyuncu 'Diğer / hiçbiri' seçti"
    end
  end

  def test_requests_do_not_depend_on_the_current_player_selection
    first = play(["2", "1", "1", "1", "1", "4"]).last.calls
    second = play(["2", "1", "2", "2", "2", "4"]).last.calls

    # Stage 2: identical whatever the player picked.
    assert_equal first[0], second[0]
    assert_equal({ problem_statement: Game::EXAMPLES[0] }, first[0][:state])
    # Stage 3 shares only the previous (problem) selection.
    assert_equal %i[problem_statement improving_characteristic], first[1][:state].keys
    assert_equal %i[problem_statement improving_characteristic worsening_characteristic], first[2][:state].keys

    same_context = play(["2", "1", "1", "3", "3", "4"]).last.calls
    assert_equal first[1], same_context[1]
    refute_includes same_context[1][:state].values, TrizMatrix::CHARACTERISTICS.fetch("freshness")
  end

  def test_request_starts_before_the_player_answers_and_stays_hidden
    started = Queue.new
    client = Fakes::Client.new do |candidates, _|
      started << true
      Fakes.result(candidates)
    end
    output = StringIO.new
    seen = []
    input = Object.new
    lines = ["2", "1", "q"]
    input.define_singleton_method(:gets) do
      # At the first stage prompt, wait until the background request has run.
      if lines.size == 1
        seen << (started.pop(timeout: 2) == true)
        seen << !output.string.include?("%")
      end
      "#{lines.shift}\n"
    end
    Game.new(client: client, input: input, output: output).run

    assert_equal [true, true], seen
  end

  def test_unexpected_client_exception_fails_closed
    client = Fakes::Client.new { |_, _| raise "boom" }
    text, stats, = play(["2", "1", "1", "3", "4"], client: client)

    assert_empty stats[:scores]
    assert_includes text, "Beklenmeyen istemci hatası"
  end

  def test_missing_credentials_with_the_real_client
    transport = Fakes::Transport.new
    client = DecisionClient.new(transport: transport, env: {})
    text, = play(["2", "1", "1", "3", "4"], client: client)

    assert_includes text, "ortam değişkeni tanımlı değil"
    assert_empty transport.requests
  end

  def test_suite_made_no_network_connection_during_gameplay
    before = NetworkGuard.attempts
    play(["2", "1", "1", "1", "1", "4"])

    assert_equal before, NetworkGuard.attempts
  end
end
