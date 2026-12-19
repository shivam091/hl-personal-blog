# encoding: UTF-8

require "csv"

# So every engine's insights agree on what a quick win or a slipping query is.
# Each engine stores its figures its own way, so the including class gives
# NAME, totals, daily, queries, pages, query_page_rows and previous_synced?.
module SearchSummary
  extend ActiveSupport::Concern

  # Positions just off the first page, where a small push gains the most
  # clicks.
  OPPORTUNITY_POSITIONS = 4.5..15.5
  # Below this, a CTR or an average position is mostly noise.
  MIN_IMPRESSIONS = 50
  # Split at the halves, since an average position is fractional and 3.6
  # reads as 4th.
  POSITION_BUCKETS = {
    "1–3" => ...3.5,
    "4–10" => 3.5...10.5,
    "11–20" => 10.5...20.5,
    "21+" => 20.5..
  }.freeze
  # Past the third page hardly anyone clicks, so CTR there says nothing.
  CURVE_POSITIONS = 30
  # How far under the site's usual CTR for its position a query has to
  # fall to be worth a better title, so ordinary scatter isn't flagged.
  CTR_SHORTFALL = 0.75

  # A page's or query's clicks against the period before, nil when that
  # period wasn't synced, so a first sync doesn't read as everything new.
  Mover = Struct.new(
    :key,
    :clicks,
    :impressions,
    :previous_clicks,
    :previous_impressions,
    keyword_init: true
  ) do
    def change
      clicks - previous_clicks.to_i
    end
  end
  MOVERS = 5
  CtrPoint = Struct.new(
    :query,
    :position,
    :ctr,
    :clicks,
    :impressions,
    :expected,
    keyword_init: true
  ) do
    def below?
      expected.to_f.positive? && ctr < expected * CTR_SHORTFALL
    end
  end

  # A period from before the first sync would read as a jump from zero.
  def previous_totals
    totals(period.previous) if previous_synced?
  end

  # So a ranking that's slipping shows before its clicks do.
  def previous_positions
    return {} unless compared?

    @previous_positions ||= queries(period.previous).to_h do |row|
      [row[:query], row.position]
    end
  end

  # So each top query's clicks and impressions can be read against the
  # same query then.
  def previous_queries
    return {} unless compared?

    @previous_queries ||= queries(period.previous).index_by do |row|
      row[:query]
    end
  end

  # Queries seen this period and not the one before, and the reverse, so
  # a post starting to rank for something, or dropping out, shows before
  # it moves the totals. Empty until the period before was synced, since
  # every query would otherwise read as new.
  def new_queries(limit: 10)
    return [] unless compared?

    before = queries(period.previous).to_set { |row| row[:query] }
    by_impressions(queries.reject { |row| before.include?(row[:query]) }, limit)
  end

  def lost_queries(limit: 10)
    return [] unless compared?

    now = queries.to_set { |row| row[:query] }
    by_impressions(
      queries(period.previous).reject { |row| now.include?(row[:query]) },
      limit
    )
  end

  # Needs something to compare with, so asking for no comparison hides
  # every change rather than the tiles' alone.
  def compared?
    period.compare? && previous_synced?
  end

  # Settled on a tie, by position and then path, since the database returns
  # ties in any order and a report would change between loads.
  def ranking_pages(queries)
    return {} if queries.empty?

    query_page_rows(queries).group_by { |row| row[:query] }.transform_values do |rows|
      rows.min_by do |row|
        [-row.impressions, -row.clicks, row.position || Float::INFINITY, row[:page_path].to_s]
      end[:page_path]
    end
  end

  def names_every_ranking_page?(_query = nil)
    true
  end

  def top_queries(limit: 10)
    queries.sort_by { |row| [-row.clicks, -row.impressions, row[:query].to_s] }.first(limit)
  end

  def opportunities(limit: 10)
    queries
      .select do |row|
        row.impressions >= MIN_IMPRESSIONS &&
          row.position &&
          OPPORTUNITY_POSITIONS.cover?(row.position)
      end
      .sort_by { |row| [-row.impressions, row[:query].to_s] }
      .first(limit || queries.size)
  end

  # Pages seen often but clicked less than the site usually is: their
  # titles and descriptions are the ones worth rewriting.
  def low_ctr_pages(limit: 10)
    site_ctr = totals.ctr
    pages
      .values
      .select { |row| row.impressions >= MIN_IMPRESSIONS && row.ctr < site_ctr }
      .sort_by { |row| [-row.impressions, row[:page_path].to_s] }
      .first(limit || pages.size)
  end

  # Each query seen often enough to judge, with the CTR the site's own
  # queries get around its position: the curve a title is measured
  # against is this blog's, not an industry average.
  def ctr_points
    @ctr_points ||= begin
      rows = queries.select do |row|
        row.impressions >= MIN_IMPRESSIONS &&
          row.position &&
          row.position <= CURVE_POSITIONS
      end
      curve = ctr_curve(rows).to_h
      rows.map do |row|
        CtrPoint.new(
          query: row[:query],
          position: row.position,
          ctr: row.ctr,
          clicks: row.clicks,
          impressions: row.impressions,
          expected: curve_at(curve, row.position)
        )
      end
    end
  end

  # Smoothed over the neighbouring positions, since few queries sit at
  # any one and a lone query would otherwise be its own curve.
  def ctr_curve(rows = ctr_points)
    (1..CURVE_POSITIONS).filter_map do |position|
      near = rows.select { |row| (row.position - position).abs <= 1 }
      impressions = near.sum(&:impressions)
      [position, near.sum(&:clicks).to_f / impressions] if impressions.positive?
    end
  end

  def below_curve(limit: 10)
    below = ctr_points.select(&:below?).sort_by do |point|
      [-point.impressions, point.query.to_s]
    end
    below.first(limit || below.size)
  end

  # Starting on Sunday, as Search Console's weeks do.
  def weekdays(field, within = period)
    figures = (within.from..within.to).zip(daily(field, within)).to_h
    weeks = (within.from.beginning_of_week(:sunday)..within.to).step(7).to_a
    weeks.index_with do |start|
      (start...(start + 7)).map { |date| figures[date] }
    end
  end

  def position_distribution(within = period)
    rows = queries(within).select(&:position)
    POSITION_BUCKETS.transform_values do |range|
      in_bucket = rows.select { |row| range.cover?(row.position) }
      {
        queries: in_bucket.size,
        clicks: in_bucket.sum(&:clicks),
        impressions: in_bucket.sum(&:impressions)
      }
    end
  end

  def top_pages(limit: MOVERS)
    top(page_movers, limit)
  end

  def trending_pages(direction, limit: MOVERS)
    trending(page_movers, direction, limit)
  end

  def top_query_movers(limit: MOVERS)
    top(query_movers, limit)
  end

  def trending_queries(direction, limit: MOVERS)
    trending(query_movers, direction, limit)
  end

  # Pages aren't split by country, so a country compared with another
  # would compare a page with itself.
  def previous_pages?
    compared? && !period.compare_countries?
  end

  # So a page reads as the post's title rather than its path.
  def page_names
    @page_names ||= FeedEntry.only(:_id, :name).to_h do |entry|
      [IndexCoverage.path_of(entry.url), entry.name]
    end
  end

  private

  # Nil on dates not synced, as the site's are; a synced one the page wasn't
  # shown on is a real zero, and a position nobody saw is no position.
  def page_series(rows, dates, synced)
    found = rows.index_by(&:date)
    synced = synced.to_set
    %i[clicks impressions position].index_with do |field|
      dates.map do |date|
        if found.key?(date)
          found[date].value(field)
        elsif synced.include?(date) && field != :position
          0
        end
      end
    end
  end

  # False for an export not every engine has the figures for, so the including
  # class can answer it instead.
  def write_csv(csv, export)
    case export
    when "queries", "opportunities"
      csv << ["Query", "Clicks", "Impressions", "CTR", "Position", "Position before"]
      rows = if export == "queries"
        top_queries(limit: queries.size)
      else
        opportunities(limit: nil)
      end
      rows.each do |row|
        before = previous_queries[row[:query]] if compared?
        csv << [
          row[:query],
          CompareChange.cell(row.clicks, before&.clicks, compare: compared?),
          CompareChange.cell(row.impressions, before&.impressions, compare: compared?),
          row.ctr.round(4),
          row.position&.round(1),
          previous_positions[row[:query]]&.round(1)
        ]
      end
    # Lost queries have no figures this period, so theirs are the period before's.
    when "new", "lost"
      csv << ["Query", "Clicks", "Impressions", "CTR", "Position"]
      rows = if export == "new"
        new_queries(limit: nil)
      else
        lost_queries(limit: nil)
      end
      rows.each do |row|
        csv << [row[:query], row.clicks, row.impressions, row.ctr.round(4), row.position&.round(1)]
      end
    when "pages"
      csv << ["Page", "Clicks", "Impressions", "CTR", "Position"]
      low_ctr_pages(limit: nil).each do |row|
        csv << [row[:page_path], row.clicks, row.impressions, row.ctr.round(4), row.position&.round(1)]
      end
    when "ctr"
      csv << ["Query", "Clicks", "Impressions", "CTR", "Position", "Usual CTR at position", "Well under usual"]
      ctr_points.sort_by { |point| [-point.impressions, point.query.to_s] }.each do |point|
        csv << [
          point.query,
          point.clicks,
          point.impressions,
          point.ctr.round(4),
          point.position.round(1),
          point.expected&.round(4),
          point.below? ? "Yes" : "No"
        ]
      end
    else
      return false
    end
    true
  end

  # An average position is fractional, but the curve has whole ones only.
  def curve_at(curve, position)
    lower = curve.keys.select { |key| key <= position }.max
    upper = curve.keys.select { |key| key >= position }.min
    return curve[lower || upper] if lower.nil? || upper.nil? || lower == upper

    curve[lower] + (curve[upper] - curve[lower]) * (position - lower) / (upper - lower)
  end

  def page_movers
    @page_movers ||= movers(pages.values, (pages(period.previous).values if previous_pages?), :page_path)
  end

  def query_movers
    @query_movers ||= movers(queries, (queries(period.previous) if compared?), :query)
  end

  # From either period, so one that lost every click still trends down.
  def movers(now, before, key)
    current = now.index_by { |row| row[key] }
    previous = before&.index_by { |row| row[key] }
    (current.keys | previous.to_h.keys).compact.map do |name|
      Mover.new(
        key: name,
        clicks: current[name]&.clicks || 0,
        impressions: current[name]&.impressions || 0,
        previous_clicks: (previous[name]&.clicks || 0 if previous),
        previous_impressions: (previous[name]&.impressions || 0 if previous)
      )
    end
  end

  def top(movers, limit)
    movers.select { |mover| mover.clicks.positive? }.sort_by do |mover|
      [-mover.clicks, -mover.impressions, mover.key.to_s]
    end.first(limit)
  end

  # Empty until the period before was synced, since every row would
  # otherwise trend up from nothing.
  def trending(movers, direction, limit)
    return [] if movers.none? { |mover| mover.previous_clicks }

    rising = direction == :up
    movers
      .select do |mover|
        rising ? mover.change.positive? : mover.change.negative?
      end
      .sort_by do |mover|
        [rising ? -mover.change : mover.change, -mover.clicks, mover.key.to_s]
      end
      .first(limit)
  end

  # Most seen first, since a query seen once is mostly noise.
  def by_impressions(rows, limit)
    rows.sort_by { |row| [-row.impressions, -row.clicks, row[:query].to_s] }.first(limit || rows.size)
  end
end
