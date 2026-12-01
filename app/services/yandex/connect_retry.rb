# encoding: UTF-8

module Yandex
  # The way to Yandex's servers drops a connection now and then, and one lost
  # that way would fail a whole sync. Any other failure may come after the
  # request arrived, and repeating it could make a submission twice.
  class ConnectRetry < Faraday::Middleware
    # Room for a lost first packet to be sent again, which takes a few seconds.
    OPEN_TIMEOUT = 10
    # Few, as every call of a sync waits this out when Yandex is down.
    TRIES = 2

    def call(env)
      tries = 0
      begin
        tries += 1
        @app.call(env)
      rescue Faraday::ConnectionFailed => e
        unless e.wrapped_exception.is_a?(Net::OpenTimeout) && tries < TRIES
          raise
        end

        retry
      end
    end
  end
end
