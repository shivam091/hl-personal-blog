# encoding: UTF-8

class SearchOpportunities
  # Just off the top spots to the second page, where a better post or
  # title moves a query furthest.
  STRIKING_POSITIONS = 4.5..20.5
  TARGET_POSITION = 3
  # A page needs this many clicks before to have lost them meaningfully.
  MIN_PREVIOUS_CLICKS = 3
  # One click fewer is chance on a page with only a few.
  MIN_LOST_CLICKS = 2
  # And to have lost at least this share, so ordinary scatter isn't flagged.
  MIN_LOSS_SHARE = 0.2
  EXPORTS = {
    "striking" => "Striking distance",
    "striking-pages" => "Pages in striking distance",
    "losing" => "Pages losing clicks"
  }.freeze

  Query = Struct.new(
    :query,
    :page_path,
    :clicks,
    :impressions,
    :ctr,
    :position,
    :expected_ctr,
    :potential_clicks,
    :low_ctr,
    :previous_impressions,
    :previous_position,
    keyword_init: true
  )
  Page = Struct.new(
    :page_path,
    :clicks,
    :impressions,
    :ctr,
    :position,
    :potential_clicks,
    :previous_impressions,
    :previous_position,
    keyword_init: true
  )
  LosingPage = Struct.new(
    :page_path,
    :clicks,
    :previous_clicks,
    :impressions,
    :previous_impressions,
    :position,
    :previous_position,
    keyword_init: true
  ) do
    def lost
      previous_clicks - clicks
    end

    # The likeliest reason, so the fix is plain: a slipped ranking needs
    # a better post, fewer searches need nothing, a lower CTR a better title.
    def cause
      if position && previous_position && position - previous_position >= 1
        "Ranking dropped"
      elsif previous_impressions.positive? &&
        impressions < previous_impressions * (1 - MIN_LOSS_SHARE)
        "Fewer searches"
      else
        "Fewer clicks per view"
      end
    end
  end

  attr_reader :period, :summary

  def initialize(period, summary: Google::SearchConsole::Summary.new(period))
    @period = period
    @summary = summary
  end

  def any?
    summary.any?
  end

  def previous_synced?
    summary.previous_synced?
  end

  # Pages aren't split by country, so they can't be judged against another one.
  def pages_compared?
    period.compare? && previous_synced? && !period.compare_countries?
  end

  def compared?
    summary.compared?
  end

  # Measured against the site's own CTR for the third spot rather than an
  # industry figure, so the gain is one this blog could actually reach.
  def striking_distance(limit: 15)
    @striking_distance ||= begin
      points = summary.ctr_points.index_by(&:query)
      target = target_ctr
      rows = summary.queries.select { |row| striking?(row) }
      # So a query says which page to rewrite.
      pages = summary.ranking_pages(rows.map { |row| row[:query] })
      before = summary.previous_queries
      rows.map do |row|
        point = points[row[:query]]
        Query.new(
          query: row[:query],
          page_path: pages[row[:query]],
          clicks: row.clicks,
          impressions: row.impressions,
          ctr: row.ctr,
          position: row.position,
          expected_ctr: point&.expected,
          low_ctr: point&.below? || false,
          previous_impressions: before[row[:query]]&.impressions,
          previous_position: before[row[:query]]&.position,
          potential_clicks: potential_clicks(row, target)
        )
      end.sort_by do |row|
        [-row.potential_clicks.to_i, -row.impressions, row.query.to_s]
      end
    end
    @striking_distance.first(limit || @striking_distance.size)
  end

  def target_ctr
    summary.ctr_curve.to_h[TARGET_POSITION]
  end

  # Google withholds the query for most clicks, so a page can be close to the top with none of its queries listed.
  def striking_pages(limit: 15)
    @striking_pages ||= begin
      before = pages_compared? ? summary.pages(period.previous) : {}
      summary.pages.values.select { |row| striking?(row) }.map do |row|
        earlier = before[row[:page_path]]
        Page.new(
          page_path: row[:page_path],
          clicks: row.clicks,
          impressions: row.impressions,
          ctr: row.ctr,
          position: row.position,
          previous_impressions: earlier&.impressions,
          previous_position: earlier&.position,
          potential_clicks: potential_clicks(row, page_target_ctr)
        )
      end.sort_by do |row|
        [-row.potential_clicks.to_i, -row.impressions, row.page_path.to_s]
      end
    end
    @striking_pages.first(limit || @striking_pages.size)
  end

  # From the pages themselves, as their CTR counts the clicks no query is named for and the queries' own doesn't.
  def page_target_ctr
    return @page_target_ctr if defined?(@page_target_ctr)

    rows = summary.pages.values.select do |row|
      row.position && row.impressions >= SearchSummary::MIN_IMPRESSIONS
    end
    @page_target_ctr = summary.ctr_curve(rows).to_h[TARGET_POSITION]
  end

  # Empty until the period before was synced, since every page would
  # otherwise read as having lost nothing.
  def losing_pages(limit: 15)
    return [] unless pages_compared?

    @losing_pages ||= begin
      now = summary.pages
      summary.pages(period.previous).values.filter_map do |before|
        current = now[before[:page_path]]
        row = LosingPage.new(
          page_path: before[:page_path],
          clicks: current&.clicks.to_i,
          previous_clicks: before.clicks,
          impressions: current&.impressions.to_i,
          previous_impressions: before.impressions,
          position: current&.position,
          previous_position: before.position
          )
        if row.previous_clicks >= MIN_PREVIOUS_CLICKS &&
          row.lost >= [MIN_LOST_CLICKS, row.previous_clicks * MIN_LOSS_SHARE].max
          row
        end
      end.sort_by { |row| [-row.lost, row.page_path.to_s] }
    end
    @losing_pages.first(limit || @losing_pages.size)
  end

  def to_csv(export)
    CSV.generate do |csv|
      case export
      when "losing"
        csv << [
          "Page", "Clicks", "Clicks before", "Lost", "Impressions", "Impressions before",
          "Position", "Position before", "Likely cause"
        ]
        losing_pages(limit: nil).each do |row|
          csv << [
            row.page_path, row.clicks, row.previous_clicks, row.lost, row.impressions, row.previous_impressions,
            row.position&.round(1), row.previous_position&.round(1), row.cause
          ]
        end
      when "striking-pages"
        csv << [
          "Page", "Clicks", "Impressions", "CTR", "Position", "Clicks to gain at position #{TARGET_POSITION}",
          *(["Impressions before", "Position before"] if pages_compared?)
        ]
        striking_pages(limit: nil).each do |row|
          csv << [
            row.page_path, row.clicks, row.impressions, row.ctr.round(4), row.position.round(1), row.potential_clicks,
            *([row.previous_impressions.to_i, row.previous_position&.round(1)] if pages_compared?)
          ]
        end
      else
        csv << [
          "Query", "Page", "Clicks", "Impressions", "CTR", "Position", "Usual CTR at position", "Low CTR",
          "Clicks to gain at position #{TARGET_POSITION}", *(["Impressions before", "Position before"] if compared?)
        ]
        striking_distance(limit: nil).each do |row|
          csv << [
            row.query, row.page_path, row.clicks, row.impressions, row.ctr.round(4), row.position.round(1),
            row.expected_ctr&.round(4), row.low_ctr ? "Yes" : "No", row.potential_clicks,
            *([row.previous_impressions.to_i, row.previous_position&.round(1)] if compared?)
          ]
        end
      end
    end
  end

  private

  def striking?(row)
    row.position &&
      STRIKING_POSITIONS.cover?(row.position) &&
      row.impressions >= SearchSummary::MIN_IMPRESSIONS
  end

  def potential_clicks(row, target)
    [(row.impressions * target - row.clicks).round, 0].max if target
  end
end
