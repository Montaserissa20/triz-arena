# frozen_string_literal: true

# YZM379 Vaka 23 — Güven Tabanlı Uyarlanabilir Çoklu Model Oylaması
#
#   ruby uygulama.rb                         interactive menu (live)
#   ruby uygulama.rb --demo-live             live demo on three cases
#   ruby uygulama.rb --demo-offline          OFFLINE simulation with fixtures
#   ruby uygulama.rb --benchmark-live --runs 5
#   ruby uygulama.rb --results
#   ruby uygulama.rb --verify-data           re-check gold labels by execution

require "optparse"
require_relative "lib/voting_app"

$stdout.set_encoding(Encoding::UTF_8)
$stdout.sync = true

# Confident case, low-confidence case (second opinion), genuine Hiçbiri case.
DEMO_CASES = %w[c01 c22 c30].freeze
options = { runs: 5, threshold: Voting::DEFAULT_THRESHOLD, plain: false, max_requests: nil, pause: 3.0, cases: [] }
mode = :menu

parser = OptionParser.new do |o|
  o.banner = "Kullanım: ruby uygulama.rb [seçenekler]"
  o.on("--demo-live", "Canlı demo (3 vaka, en fazla 6 istek)") { mode = :demo_live }
  o.on("--demo-offline", "Çevrimdışı SİMÜLASYON demosu") { mode = :demo_offline }
  o.on("--benchmark-live", "Canlı benchmark") { mode = :benchmark }
  o.on("--results", "Ölçüm özetini göster") { mode = :results }
  o.on("--verify-data", "Altın etiketleri yürüterek doğrula") { mode = :verify }
  o.on("--runs N", Integer, "Benchmark koşu sayısı (varsayılan 5)") { |v| options[:runs] = v }
  o.on("--threshold X", Float, "Güven eşiği (varsayılan 0.80)") { |v| options[:threshold] = v }
  o.on("--max-requests N", Integer, "Ortak istek bütçesi") { |v| options[:max_requests] = v }
  o.on("--pause S", Float, "Benchmark koşuları arası bekleme (sn)") { |v| options[:pause] = v }
  o.on("--case ID", "Demo için vaka (tekrarlanabilir)") { |v| options[:cases] << v }
  o.on("--plain", "Renksiz düz metin") { options[:plain] = true }
end

begin
  parser.parse!(ARGV)
  raise OptionParser::InvalidArgument, "--runs en az 1 olmalı" unless options[:runs].positive?
  raise OptionParser::InvalidArgument, "--threshold 0 ile 1 arasında olmalı" unless options[:threshold].between?(0, 1)
  raise OptionParser::InvalidArgument, "--max-requests negatif olamaz" if options[:max_requests]&.negative?
rescue OptionParser::ParseError => e
  warn e.message
  warn parser.banner
  exit 2
end

color = $stdout.tty? && !ENV.key?("NO_COLOR") && !options[:plain]
case_set = CaseLibrary.load_cases
gold = CaseLibrary.load_gold(case_set)

case mode
when :results
  VotingApp.new(case_set: case_set, gold: gold, primary: FixtureClient.new(model: DecisionClient::FLASH_MODEL, fixtures: {}),
                secondary: FixtureClient.new(model: DecisionClient::MODEL, fixtures: {}),
                threshold: options[:threshold], color: color).show_results
when :verify
  require_relative "lib/gold_verifier"
  checks = case_set.cases.map { |c| GoldVerifier.check(c, gold) }
  checks.each { |ch| puts "#{ch.ok? ? 'OK ' : 'HATA'} #{ch.case_id} gözlenen=#{ch.observation.kind}:#{ch.observation.value.inspect} etiket=#{ch.labelled}" }
  puts "Uyuşmazlık: #{checks.count { |ch| !ch.ok? }} / #{checks.size} (Ruby #{RUBY_VERSION})"
  exit(checks.all?(&:ok?) ? 0 : 1)
when :demo_offline
  fixtures = FixtureClient.load
  app = VotingApp.new(case_set: case_set, gold: gold, threshold: options[:threshold], color: color, simulated: true,
                      primary: FixtureClient.new(model: DecisionClient::FLASH_MODEL, fixtures: fixtures.fetch("fixtures")),
                      secondary: FixtureClient.new(model: DecisionClient::MODEL, fixtures: fixtures.fetch("fixtures")))
  app.demo(options[:cases].empty? ? fixtures.fetch("cases") : options[:cases])
else
  limit = options[:max_requests] || (mode == :benchmark ? options[:runs] * VotingApp::REQUESTS_PER_RUN : 30)
  guard = RequestGuard.new(limit: limit)
  primary = DecisionClient.new(model: DecisionClient::FLASH_MODEL, guard: guard)
  secondary = DecisionClient.new(model: DecisionClient::MODEL, guard: guard)
  app = VotingApp.new(case_set: case_set, gold: gold, primary: primary, secondary: secondary, guard: guard,
                      threshold: options[:threshold], color: color, pause_seconds: options[:pause])
  case mode
  when :demo_live then app.demo(options[:cases].empty? ? DEMO_CASES : options[:cases])
  when :benchmark
    report = app.benchmark(options[:runs])
    exit(report && report.dig("meta", "status") == "complete" ? 0 : 1)
  else app.run
  end
end
