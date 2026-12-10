# frozen_string_literal: true

# Subprocess harness used only by GoldVerifier for reviewed fixtures in
# data/cases.json. It never receives user input or model output.
# Usage: ruby tools/run_case.rb PATH_TO_SNIPPET
path = ARGV.fetch(0)
begin
  load(path)
rescue Exception => e # rubocop:disable Lint/RescueException -- report every outcome
  $stdout.flush
  $stderr.write("RUBY_CASE_RAISED:#{e.class.name}\n")
  exit!(3)
end
$stdout.flush
exit!(0)
