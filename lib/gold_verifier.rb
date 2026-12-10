# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"
require_relative "case_library"

# Independently checks gold labels by running each REVIEWED fixture from
# data/cases.json in a separate Ruby process. It is never used for user input
# or model output, and the API key is removed from the child environment.
module GoldVerifier
  HARNESS = File.expand_path("../tools/run_case.rb", __dir__)
  RAISED = /^RUBY_CASE_RAISED:(\S+)$/
  TIMEOUT_SECONDS = 15
  CHILD_ENV = { "triz-arena" => nil, "RUBYOPT" => nil, "RUBYLIB" => nil }.freeze

  Observation = Data.define(:kind, :value)
  Check = Data.define(:case_id, :observation, :expected, :labelled) do
    def ok? = expected == labelled
  end

  module_function

  def observe(ruby_case)
    Dir.mktmpdir("ruby-case") do |dir|
      path = File.join(dir, "#{ruby_case.id}.rb")
      File.binwrite(path, "#{ruby_case.code}\n")
      stdout, stderr, status = run(path)
      stdout = stdout.gsub("\r\n", "\n")
      raised = stderr[RAISED, 1]
      if raised
        return Observation.new(kind: stdout.empty? ? :error : :ambiguous, value: raised)
      end
      return Observation.new(kind: :failed, value: "çıkış kodu #{status.exitstatus}") unless status.success?

      Observation.new(kind: :output, value: stdout.delete_suffix("\n"))
    end
  end

  # The option id the observation supports: one match, or "hicbiri" when no
  # concrete option matches. Returns nil when the case is not verifiable.
  def expected_answer(ruby_case, observation)
    return nil unless %i[output error].include?(observation.kind)

    matches = ruby_case.options.select { |o| o.kind == observation.kind && o.value == observation.value }
    return CaseLibrary::NONE if matches.empty?

    matches.size == 1 ? matches.first.id : nil
  end

  def check(ruby_case, gold)
    observation = observe(ruby_case)
    Check.new(case_id: ruby_case.id, observation: observation,
              expected: expected_answer(ruby_case, observation),
              labelled: gold.fetch(ruby_case.id).answer)
  end

  def run(path)
    command = [RbConfig.ruby, "--disable-gems", HARNESS, path]
    Open3.popen3(CHILD_ENV, *command) do |stdin, stdout, stderr, waiter|
      stdin.close
      out = Thread.new { stdout.read }
      err = Thread.new { stderr.read }
      unless waiter.join(TIMEOUT_SECONDS)
        Process.kill(:KILL, waiter.pid)
        raise Timeout::Error, "vaka zaman aşımına uğradı"
      end
      [out.value.to_s, err.value.to_s, waiter.value]
    end
  end
end
