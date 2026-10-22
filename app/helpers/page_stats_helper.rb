# encoding: UTF-8

module PageStatsHelper
  # Busiest first so what matters is read first; ties fall back to the key
  # so the order doesn't shuffle between page loads.
  def ranked_counts(counts)
    counts.map { |key, count| [key, count.to_i] }.sort_by do |key, count|
      [-count, key.to_s]
    end
  end

  # The frontend keys days as strings; one it wrote oddly is shown as-is
  # rather than breaking the page.
  def day_label(day)
    tag.time(l(Date.iso8601(day.to_s)), datetime: day)
  rescue Date::Error
    day
  end
end
