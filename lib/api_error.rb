# encoding: UTF-8

# Keeps the HTTP status, since whether a refusal is worth another try
# depends on it.
class ApiError < StandardError
  attr_reader :status

  def initialize(message, status: nil)
    super(message)
    @status = status
  end
end
