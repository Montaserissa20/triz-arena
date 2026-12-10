# frozen_string_literal: true

require "json"

# JSON parsing that rejects duplicate object keys, so a response such as
# {"a": 0.1, "a": 0.9} cannot silently keep only one value.
module StrictJson
  class DuplicateKey < JSON::ParserError; end

  # Hash subclass used only as the parser's object_class.
  class StrictObject < Hash
    def []=(key, value)
      raise DuplicateKey, "yinelenen anahtar: #{key}" if key?(key)

      super
    end
  end

  def self.parse(text) = JSON.parse(text, object_class: StrictObject)
end
