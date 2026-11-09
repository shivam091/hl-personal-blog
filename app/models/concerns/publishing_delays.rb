# encoding: UTF-8

# Shared, so one engine's delays can be read against another's.
module PublishingDelays
  BUCKETS = {"0" => 0..0, "1" => 1..1, "2–3" => 2..3, "4–7" => 4..7, "8–14" => 8..14, "15–28" => 15..28, "29+" => 29..}.freeze

  def counts
    BUCKETS.transform_values { |range| days.count { |delay| range.cover?(delay) } }
  end

  def median
    return if days.empty?

    sorted = days.sort
    (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2.0
  end
end
