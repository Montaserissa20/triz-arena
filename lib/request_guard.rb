# frozen_string_literal: true

# Request budget and cost lock shared by every DecisionClient of a session.
# Thread-safe, because game mode sends requests from a background thread.
class RequestGuard
  attr_reader :limit

  def initialize(limit: nil)
    raise ArgumentError, "limit negatif olamaz" if limit && (!limit.is_a?(Integer) || limit.negative?)

    @limit = limit
    @count = 0
    @locked_reason = nil
    @mutex = Mutex.new
  end

  # Claims one inference request. Returns :ok, :locked or :exhausted.
  def reserve
    @mutex.synchronize do
      next :locked if @locked_reason
      next :exhausted if @limit && @count >= @limit

      @count += 1
      :ok
    end
  end

  # After a charge or HTTP 402 no client may send another request.
  def lock!(reason)
    @mutex.synchronize { @locked_reason ||= reason }
  end

  def locked? = !locked_reason.nil?

  def locked_reason = @mutex.synchronize { @locked_reason }

  def count = @mutex.synchronize { @count }

  def remaining = @limit && @mutex.synchronize { @limit - @count }
end
