# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/gold_verifier"
require "tmpdir"

class TestCaseLibrary < Minitest::Test
  def setup
    @set = CaseLibrary.load_cases
    @gold = CaseLibrary.load_gold(@set)
  end

  def test_benchmark_size_and_balance
    assert_operator @set.cases.size, :>=, 30
    assert_equal 5, @set.workloads.size
    @set.workloads.each_key { |w| assert_operator @set.by_workload(w).size, :>=, 6, w }
    assert_equal %w[kolay orta zor], @set.cases.map(&:difficulty).uniq.sort
    answers = @gold.values.map(&:answer).tally
    assert_operator answers.fetch("hicbiri"), :>=, 5
    assert_operator answers.except("hicbiri").size, :>=, 4, "correct answers should not sit in one position"
  end

  def test_every_case_has_an_explicit_final_hicbiri_option
    @set.cases.each do |c|
      assert_equal "hicbiri", c.options.last.id
      assert_equal 1, c.options.count(&:none?)
      assert_equal c.option_ids.uniq, c.option_ids
      assert_operator c.options.size, :>=, 4
    end
  end

  # Ground truth is re-derived by running every reviewed fixture in a
  # separate Ruby process; nothing here touches the network.
  def test_gold_labels_match_independent_execution
    assert_equal "3.4", RUBY_VERSION[0, 3]
    failures = @set.cases.map { |c| GoldVerifier.check(c, @gold) }.reject(&:ok?)

    assert_empty failures.map { |f| "#{f.case_id}: #{f.observation.to_h} expected=#{f.expected} labelled=#{f.labelled}" }
  end

  def test_verifier_logic_and_child_environment
    ruby_case = CaseLibrary::RubyCase.new(
      id: "c99", workload: "W1", difficulty: "kolay", title: "t", code: 'p ENV.key?("triz-arena")',
      options: [CaseLibrary::CaseOption.new(id: "a", kind: :output, value: "true"),
                CaseLibrary::CaseOption.new(id: "b", kind: :output, value: "false"),
                CaseLibrary::CaseOption.new(id: "c", kind: :error, value: "KeyError"),
                CaseLibrary::CaseOption.new(id: "hicbiri", kind: :none, value: nil)]
    )
    previous = ENV.fetch("triz-arena", nil)
    ENV["triz-arena"] = "fake-test-key"
    observation = GoldVerifier.observe(ruby_case)
    assert_equal "b", GoldVerifier.expected_answer(ruby_case, observation), "API key must not reach the child process"
  ensure
    previous ? ENV.store("triz-arena", previous) : ENV.delete("triz-arena")
  end

  def test_expected_answer_rules
    ruby_case = @set.fetch("c01")
    observation = GoldVerifier::Observation
    assert_equal "c", GoldVerifier.expected_answer(ruby_case, observation.new(kind: :output, value: "[20, 40]"))
    assert_equal "hicbiri", GoldVerifier.expected_answer(ruby_case, observation.new(kind: :output, value: "[]"))
    assert_equal "b", GoldVerifier.expected_answer(ruby_case, observation.new(kind: :error, value: "NameError"))
    assert_nil GoldVerifier.expected_answer(ruby_case, observation.new(kind: :ambiguous, value: "NameError"))
  end

  def test_inference_input_never_contains_gold_data
    refute_includes File.read(CaseLibrary::CASES_PATH), "explanation"
    @set.cases.each { |c| assert_equal %i[id workload difficulty title code options], c.to_h.keys }

    transport = Fakes::Transport.new
    client = DecisionClient.new(model: DecisionClient::FLASH_MODEL, transport: transport, env: Fakes::FAKE_ENV)
    client.decide_batch(state: Voting::STATE, questions: Voting.questions_for(@set.cases))
    body = transport.posts.fetch(0)[:body]
    payload = JSON.parse(body)

    assert_equal @set.cases.map(&:id), payload["questions"].keys
    @gold.each_value { |label| refute_includes body, label.explanation }
    refute_match(/"(answer|gold|correct|expected)"/, body)
  end

  def test_cases_load_without_the_gold_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "cases.json")
      File.write(path, File.read(CaseLibrary::CASES_PATH))
      assert_equal 30, CaseLibrary.load_cases(path).cases.size
      assert_raises(CaseLibrary::InvalidData) { CaseLibrary.load_gold(@set, File.join(dir, "gold.json")) }
    end
  end

  def mutate_cases
    document = JSON.parse(File.read(CaseLibrary::CASES_PATH))
    yield document
    Dir.mktmpdir do |dir|
      path = File.join(dir, "cases.json")
      File.write(path, JSON.generate(document))
      CaseLibrary.load_cases(path)
    end
  end

  def test_invalid_case_data_is_rejected
    mutations = [
      ->(d) { d["cases"][1]["id"] = d["cases"][0]["id"] },
      ->(d) { d["cases"][0]["options"][1]["id"] = "a" },
      ->(d) { d["cases"][0]["options"].pop },
      ->(d) { d["cases"][0]["answer"] = "c" },
      ->(d) { d["cases"][0]["options"][0] = { "id" => "a", "error" => "not a class" } },
      ->(d) { d["cases"][0]["options"][0] = { "id" => "a", "output" => "x", "error" => "KeyError" } },
      ->(d) { d["cases"][0]["options"][1] = d["cases"][0]["options"][0].merge("id" => "b") },
      ->(d) { d["cases"][0]["workload"] = "W9" },
      ->(d) { d["cases"][0]["code"] = [] }
    ]
    mutations.each_with_index do |mutation, i|
      assert_raises(CaseLibrary::InvalidData, "mutation #{i}") { mutate_cases(&mutation) }
    end
  end

  def test_duplicate_json_keys_and_bad_gold_are_rejected
    Dir.mktmpdir do |dir|
      dup = File.join(dir, "dup.json")
      File.write(dup, '{"workloads":{"W1":"x"},"cases":[],"cases":[]}')
      assert_raises(CaseLibrary::InvalidData) { CaseLibrary.load_cases(dup) }

      gold = JSON.parse(File.read(CaseLibrary::GOLD_PATH))
      [->(g) { g["labels"]["c01"]["answer"] = "z" }, ->(g) { g["labels"].delete("c30") },
       ->(g) { g["labels"]["c01"]["explanation"] = "" }].each do |mutation|
        copy = JSON.parse(JSON.generate(gold))
        mutation.call(copy)
        path = File.join(dir, "gold.json")
        File.write(path, JSON.generate(copy))
        assert_raises(CaseLibrary::InvalidData) { CaseLibrary.load_gold(@set, path) }
      end
    end
  end

  def test_option_texts
    c = @set.fetch("c05")
    assert_equal "Çıktı: [1, 2, 3, 4, 5]\\n[1, 2, 3, 4, 5]", c.label("a")
    assert_equal "Prints exactly:\n[1, 2, 3, 4, 5]\n[1, 2, 3, 4, 5]", c.candidates.fetch("a")
    assert_equal "Prints nothing to standard output.", @set.fetch("c21").candidates.fetch("c")
    assert_equal "Raises KeyError.", @set.fetch("c09").candidates.fetch("c")
    assert_raises(KeyError) { @set.fetch("c00") }
  end
end
