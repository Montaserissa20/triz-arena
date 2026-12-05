# frozen_string_literal: true

# TRIZ Arena entry point: ruby yenilik.rb [--plain]

require_relative "lib/game"

$stdout.set_encoding(Encoding::UTF_8)
$stdout.sync = true

color = $stdout.tty? && !ENV.key?("NO_COLOR") && !ARGV.include?("--plain")

Game.new(client: DecisionClient.new, color: color).run
