# encoding: UTF-8

# So the services can't drift apart in how they're run.
module Callable
  def call(...)
    new(...).call
  end
end
