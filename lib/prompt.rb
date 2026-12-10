# frozen_string_literal: true

# Line-based terminal input with safe number parsing and Windows encoding
# handling. 'q' (or end of input) raises Prompt::Quit.
class Prompt
  QUIT_WORDS = %w[q çık exit].freeze

  class Quit < StandardError; end

  def initialize(input, output)
    @input = input
    @out = output
  end

  def line(text)
    @out.print text
    @out.flush
    raw = @input.gets
    raise Quit if raw.nil?

    value = to_utf8(raw).delete_prefix("﻿").strip
    raise Quit if QUIT_WORDS.include?(value.downcase)

    value
  end

  def number(max, text = "Seçiminiz")
    loop do
      value = Integer(line("#{text} (1-#{max}): "), 10, exception: false)
      return value if value&.between?(1, max)

      @out.puts "Geçersiz seçim. 1 ile #{max} arasında bir sayı girin."
    end
  end

  def yes?(text)
    loop do
      answer = line("#{text} (e/h): ").downcase
      return true if %w[e evet y yes].include?(answer)
      return false if %w[h hayır hayir n no].include?(answer)

      @out.puts "Lütfen 'e' veya 'h' yazın."
    end
  end

  private

  # Windows consoles may deliver bytes in the console code page.
  def to_utf8(text)
    copy = text.dup.force_encoding(Encoding::UTF_8)
    return copy if copy.valid_encoding?

    copy.force_encoding(Encoding.find("locale")).encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
  end
end
