# encoding: UTF-8

# Another engine beside Google over the same days, page by page and query by
# query, so where one ranks the blog better than the other shows. Google's
# every search type, as the engine's totals don't say which they cover.
class EngineComparison
  # A position on fewer impressions than this is mostly noise.
  MIN_IMPRESSIONS = 10
  # An average position moves a place or two from week to week, so a smaller
  # gap says nothing about either engine.
  POSITION_GAP = 3

  Row = Struct.new(
    :key,
    :engine_clicks,
    :google_clicks,
    :engine_impressions,
    :google_impressions,
    :engine_position,
    :google_position,
    keyword_init: true
  ) do
    def clicks
      engine_clicks + google_clicks
    end

    def engine_share
      engine_clicks.fdiv(clicks) if clicks.positive?
    end

    # Positive where the other engine ranks it higher, so the sign says which
    # is ahead. Only where both saw it often enough to judge.
    def gap
      unless engine_impressions >= MIN_IMPRESSIONS &&
        google_impressions >= MIN_IMPRESSIONS &&
        engine_position &&
        google_position
        return
      end

      google_position - engine_position
    end

    def leader
      return unless gap&.abs&.>=(POSITION_GAP)

      gap.positive? ? :engine : :google
    end
  end

  attr_reader :period

  def initialize(period, engine:, google:)
    @period = period
    @engine = engine
    @google = google
  end

  def any?
    @engine.any? && @google.any?
  end

  # Both engines synced from before the period compared with, so one that
  # wasn't yet doesn't hand the other every click.
  def compared?
    @engine.compared? && @google.compared?
  end

  def engine_total(field, within = period)
    @engine.totals(within).public_send(field)
  end

  def google_total(field, within = period)
    @google.totals(within).public_send(field)
  end

  def engine_share(field, within = period)
    total = engine_total(field, within) + google_total(field, within)
    engine_total(field, within).fdiv(total) if total.positive?
  end

  # As a percentage of each bucket's figure, worked out from the bucket's
  # own sums rather than averaged over its days. A day either engine wasn't
  # synced for is left out of both, so a gap isn't read as one engine
  # taking every click.
  def share(field, granularity, within = period)
    pairs = @engine.daily(field, within).zip(@google.daily(field, within)).map do |other, google|
      other && google ? [other, google] : [nil, nil]
    end
    other, google = pairs.transpose.map do |values|
      granularity.sums_for(within, values)
    end
    other.zip(google).map do |found, seen|
      if found && seen && (found + seen).positive?
        (found.to_f / (found + seen) * 100).round(1)
      end
    end
  end

  # Most clicked first, since that's where a difference costs most readers.
  def pages(limit: 10)
    joined(@engine.pages.values, @google.pages.values, :page_path, limit)
  end

  # Joined on the words, whatever their case, as the two engines don't
  # always report a query the same way.
  def queries(limit: 10)
    joined(@engine.queries, @google.queries, :query, limit) do |query|
      query.to_s.downcase.squish
    end
  end

  # The queries one engine ranks clearly higher than the other, most seen
  # first, so the gap worth closing is the one at the top.
  def leaders(engine, limit: 10)
    queries(limit: nil)
      .select { |row| row.leader == engine }
      .sort_by do |row|
        [-(row.engine_impressions + row.google_impressions), row.key.to_s]
      end
      .first(limit)
  end

  private

  def joined(engine_rows, google_rows, key, limit)
    normal = block_given? ? ->(value) { yield value } : :itself.to_proc
    other = engine_rows.index_by { |row| normal.(row[key]) }
    google = google_rows.index_by { |row| normal.(row[key]) }
    rows = (other.keys | google.keys).compact.map do |name|
      found, seen = other[name], google[name]
      Row.new(
        key: (found || seen)[key],
        engine_clicks: found&.clicks || 0,
        google_clicks: seen&.clicks || 0,
        engine_impressions: found&.impressions || 0,
        google_impressions: seen&.impressions || 0,
        engine_position: found&.position,
        google_position: seen&.position
      )
    end
    rows.sort_by do |row|
      [-row.clicks, -(row.engine_impressions + row.google_impressions), row.key.to_s]
    end.first(limit || rows.size)
  end
end
