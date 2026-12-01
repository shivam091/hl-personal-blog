# encoding: UTF-8

require "rails_helper"

RSpec.describe Yandex::ConnectRetry do
  let(:env) { Faraday::Env.new }

  def failing(times, error)
    calls = 0
    app = lambda do |_|
      calls += 1
      raise Faraday::ConnectionFailed, error if calls <= times

      :answer
    end
    [described_class.new(app), -> { calls }]
  end

  it "tries again when the connection never opened" do
    middleware, calls = failing(1, Net::OpenTimeout.new("slow"))

    expect(middleware.call(env)).to eq(:answer)
    expect(calls.call).to eq(2)
  end

  it "gives up after its last try" do
    middleware, calls = failing(5, Net::OpenTimeout.new("slow"))

    expect { middleware.call(env) }.to raise_error(Faraday::ConnectionFailed)
    expect(calls.call).to eq(described_class::TRIES)
  end

  it "doesn't repeat a request that may have arrived" do
    middleware, calls = failing(1, Errno::ECONNRESET.new)

    expect { middleware.call(env) }.to raise_error(Faraday::ConnectionFailed)
    expect(calls.call).to eq(1)
  end
end
