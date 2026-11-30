# encoding: UTF-8

module Yandex
  # Yandex gives these lists a page at a time, so one answer alone could leave
  # some out.
  module SampleLists
    # Yandex allows no more, and fewer would cost more calls.
    PAGE_SIZE = 100

    private

    def samples(path)
      found = []
      loop do
        answer = @client.get(path, offset: found.size, limit: PAGE_SIZE)
        batch = Array(answer["samples"])
        found.concat(batch)
        return found if batch.empty? || found.size >= answer["count"].to_i
      end
    end
  end
end
