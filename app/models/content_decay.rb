# encoding: UTF-8

require "csv"

# One queue of entries to update, from every sign that one has gone stale:
# still read though long unchanged, losing the search clicks it had, or
# slipping down the results. One list rather than three, so an entry that
# shows several signs is seen to come first.
class ContentDecay
  # A place lost on average, so a ranking wobbling within a spot isn't
  # called a slip.
  POSITION_SLIP = 1.0
  MIN_AGES = {
    "3" => "3+ months",
    "6" => "6+ months",
    "12" => "1+ year",
    "24" => "2+ years"
  }.freeze
  DAYS_PER_MONTH = 30.44
  CSV_HEADERS = [
    "Rank", "URL", "Title", "Type", "Published", "Updated", "Days since update", "Views", "Views before"
  ].freeze

  Search = Struct.new(
    :name,
    :clicks,
    :previous_clicks,
    :impressions,
    :previous_impressions,
    :position,
    :previous_position,
    keyword_init: true
  ) do
    def lost_clicks
      previous_clicks ? [previous_clicks - clicks, 0].max : 0
    end

    def seen?
      !position.nil? || !previous_position.nil? || clicks.positive?
    end
  end
  Row = Struct.new(
    :item,
    :reasons,
    :age_days,
    :previous_views,
    :searches,
    keyword_init: true
  ) do
    def lost_clicks
      searches.sum(&:lost_clicks)
    end
  end

  attr_reader :content, :ai_pages

  # Google's first, as it stands in while no engine has synced.
  def initialize(content, opportunities, ai_pages: AiPageFigures.new, type: nil, min_age_months: nil, today: Date.current)
    @content = content
    @engines = opportunities
    @ai_pages = ai_pages
    @type = type
    @min_age_days = (min_age_months.to_i * DAYS_PER_MONTH).round if min_age_months.to_i.positive?
    @today = today
  end

  # Any engine will do, as each is judged only on what it was synced for.
  def compared?
    engines.any? { |engine| engine_compared?(engine) }
  end

  # Named on the page, so an entry slipping on one of them isn't taken for
  # holding its place.
  def uncompared_names
    if period.compare?
      engines.reject { |engine| engine_compared?(engine) }.map do |engine|
        name_of(engine)
      end
    else
      []
    end
  end

  def engine_names
    engines.map { |engine| name_of(engine) }
  end

  # Most signs first, then what costs most now: search clicks lost, then
  # readers, then time since the last update.
  def rows
    @rows ||= begin
      views_before = (content.blog_stats.by_page(:views, period.previous) if period.compare?)
      figures = engines.map { |engine| figures_of(engine) }
      content.items.filter_map do |item|
        next if @type && item.type != @type

        age_days = (@today - item.entry.last_modified_at.to_date).to_i
        next if @min_age_days && age_days < @min_age_days

        reasons = [
          stale_reason(item, age_days),
          *figures.map { |found| search_reason(item, found) }
        ].compact
        next if reasons.empty?

        Row.new(
          item: item,
          reasons: reasons,
          age_days: age_days,
          previous_views: views_before&.fetch(item.path, 0),
          searches: figures.map { |found| search_of(item, found) }
        )
      end.sort_by do |row|
        [-row.reasons.size, -row.lost_clicks, -row.item.views, -row.age_days, row.item.path]
      end
    end
  end

  def to_csv
    CSV.generate do |csv|
      csv << [
        *CSV_HEADERS,
        *engine_names.flat_map do |name|
          [
            "#{name} clicks", "#{name} clicks before", "#{name} impressions", "#{name} impressions before",
            "#{name} position", "#{name} position before"
          ]
        end,
        *ai_pages.csv_headings,
        "Reasons"
      ]
      rows.each.with_index(1) do |row, rank|
        entry = row.item.entry
        csv << [
          rank, entry.url, entry.name, entry.type, entry.published_at&.utc&.iso8601, entry.last_modified_at&.utc&.iso8601,
          row.age_days, row.item.views, row.previous_views,
          *row.searches.flat_map do |search|
            [
              search.clicks, search.previous_clicks, search.impressions, search.previous_impressions,
              search.position&.round(1), search.previous_position&.round(1)
            ]
          end,
          *ai_pages.totals(row.item.path),
          row.reasons.join("; ")
        ]
      end
    end
  end

  private

  def period
    content.blog_stats.period
  end

  Figures = Struct.new(:name, :losing, :now, :before, keyword_init: true)

  def engines
    @synced_engines ||= @engines.select(&:any?).presence || @engines.first(1)
  end

  # Only while the period before was synced, and is being compared with,
  # since otherwise every entry would read as having lost nothing.
  def engine_compared?(engine)
    period.compare? && engine.any? && engine.pages_compared?
  end

  def name_of(engine)
    engine.summary.class::NAME
  end

  def figures_of(engine)
    compared = engine_compared?(engine)
    Figures.new(
      name: name_of(engine),
      losing: compared ? engine.losing_pages(limit: nil).index_by(&:page_path) : {},
      now: engine.summary.pages,
      before: compared ? engine.summary.pages(period.previous) : {}
    )
  end

  def search_of(item, figures)
    current, previous = figures.now[item.path], figures.before[item.path]
    Search.new(
      name: figures.name,
      clicks: current&.clicks.to_i,
      previous_clicks: previous&.clicks,
      impressions: current&.impressions.to_i,
      previous_impressions: previous&.impressions,
      position: current&.position,
      previous_position: previous&.position
    )
  end

  def stale_reason(item, age_days)
    "Not updated in #{months(age_days)}, still read #{item.views} times" if content.worth_refreshing?(item, today: @today)
  end

  # A slip already behind lost clicks is left to that reason, so one cause
  # isn't counted as two signs; the same loss on two engines is two, as
  # each ranks the entry for itself.
  def search_reason(item, figures)
    losing, current, previous = figures.losing[item.path], figures.now[item.path], figures.before[item.path]
    if losing
      "Lost #{losing.lost} of #{losing.previous_clicks} #{figures.name} clicks: #{losing.cause.downcase}"
    elsif slipped?(current, previous)
      "Slipped from position #{previous.position.round(1)} to #{current.position.round(1)} on #{figures.name}"
    end
  end

  def slipped?(current, previous)
    current&.position &&
      previous&.position &&
      previous.impressions >= SearchSummary::MIN_IMPRESSIONS &&
      current.position - previous.position >= POSITION_SLIP
  end

  def months(days)
    count = (days / DAYS_PER_MONTH).floor
    count >= 24 ? "#{count / 12} years" : "#{count} months"
  end
end
