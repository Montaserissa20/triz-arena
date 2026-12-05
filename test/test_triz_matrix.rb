# frozen_string_literal: true

require_relative "test_helper"

class TestTrizMatrix < Minitest::Test
  def test_five_categories_plus_other
    assert_equal 6, TrizMatrix.problem_candidates.size
    assert_equal "other", TrizMatrix.problem_candidates.keys.last
  end

  def test_every_offered_contradiction_has_a_valid_candidate_set
    TrizMatrix::PROBLEMS.each_key do |problem|
      contradictions = TrizMatrix.contradiction_candidates(problem)
      assert contradictions.key?("other")
      assert_operator contradictions.size, :>=, 4

      contradictions.keys.reject { |id| id == "other" }.each do |worsening|
        solutions = TrizMatrix.solution_candidates(problem, worsening)
        assert solutions.key?("other"), "#{problem}/#{worsening}"
        assert_equal 4, solutions.size
        assert((solutions.keys - ["other"]).all? { |id| TrizMatrix::PRINCIPLES.key?(id) })
      end
    end
  end

  def test_candidates_depend_on_the_contradiction
    sets = TrizMatrix.pairs.map { |pair| TrizMatrix.solution_candidates(*pair) }

    assert_equal 20, sets.size
    assert_equal sets.size, sets.uniq.size
    assert_operator sets.map(&:keys).uniq.size, :>, 10
  end

  def test_every_principle_is_used
    used = TrizMatrix::CELLS.values.flat_map { |row| row.values.flat_map(&:keys) }.uniq

    assert_empty TrizMatrix::PRINCIPLES.keys - used
  end

  def test_lookup_is_deterministic_and_accepts_symbols
    expected = TrizMatrix.solution_candidates("performance", "memory")

    assert_equal expected, TrizMatrix.solution_candidates(:performance, :memory)
    assert_equal %w[bounded_caching segmentation preliminary_action other], expected.keys
  end

  def test_unsupported_contradictions_abstain
    [%w[performance usability], %w[other memory], %w[performance other], ["unknown", nil], [nil, nil]].each do |pair|
      assert_empty TrizMatrix.solution_candidates(*pair)
      refute TrizMatrix.supported?(*pair)
    end
    assert_empty TrizMatrix.contradiction_candidates("other")
  end

  def test_classic_and_software_principles_are_distinguished
    classic = TrizMatrix::PRINCIPLES.values.select { |p| p.kind == :classic }

    assert_equal [1, 10, 15, 23, 24], classic.map(&:number).sort
    assert_equal "yazılım uyarlaması", TrizMatrix::PRINCIPLES.fetch("async_queue").tag
  end
end
