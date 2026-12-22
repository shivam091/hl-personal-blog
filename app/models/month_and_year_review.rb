# encoding: UTF-8

class MonthAndYearReview
  FIRST_MONTH = Period::START
  TOP = 5

  # The year or month so far is set against the same days a year or month
  # earlier, since the stretch just before it is the end of the last one, not
  # like for like.
  Span = Struct.new(:key, :label, :from, :to, :compare, keyword_init: true) do
    # A comparison picked on the page replaces the span's own, which is only
    # the better default for a year not yet over.
    def period(picked = {})
      picked = picked.to_h.symbolize_keys.slice(:compare, :vs_from, :vs_to).compact_blank
      Period.new({from: from.iso8601, to: to.iso8601, compare: compare}.compact.merge(picked))
    end
  end
  Figure = Struct.new(
    :label,
    :icon,
    :hint,
    :current,
    :previous,
    :format,
    keyword_init: true
  )

  class << self
    def spans(today: Date.current)
      last_full_day = today - 1
      months = (1..).lazy.map do |back|
        (today << back).beginning_of_month
      end.take_while { |month| month >= FIRST_MONTH }.map do |month|
        Span.new(
          key: month.strftime("%Y-%m"),
          label: I18n.l(month, format: "%B %Y"),
          from: month,
          to: month.end_of_month
        )
      end.to_a
      this_year = Span.new(
        key: today.year.to_s,
        label: "#{today.year} so far",
        from: today.beginning_of_year,
        to: last_full_day,
        compare: "year"
      )
      years = (FIRST_MONTH.year...today.year).to_a.reverse.map do |year|
        Span.new(
          key: year.to_s,
          label: year.to_s,
          from: Date.new(year),
          to: Date.new(year).end_of_year
        )
      end
      this_month = Span.new(
        key: today.strftime("%Y-%m"),
        label: "#{I18n.l(today, format: "%B %Y")} so far",
        from: today.beginning_of_month,
        to: last_full_day,
        compare: "month"
      )
      months.unshift(this_month) if last_full_day >= this_month.from
      listed_years = []
      listed_years << this_year if last_full_day >= this_year.from
      listed_years.concat(years)
      {
        months: months,
        years: listed_years
      }
    end

    def span(key, today: Date.current)
      months = spans(today: today)[:months]
      all = [*months, *spans(today: today)[:years]]
      all.find { |span| span.key == key.to_s } || months.find do |span|
        span.compare.nil?
      end || all.first
    end
  end

  attr_reader :stats, :search, :mixpanel, :ai, :bing_ai, :engines

  def initialize(stats, search:, mixpanel:, engines: [], ai: Google::SearchConsole::GenerativeAiSummary.new(stats.period), bing_ai: Bing::AiSearch.new(stats.period))
    @stats = stats
    @search = search
    @mixpanel = mixpanel
    @ai = ai
    @bing_ai = bing_ai
    @engines = engines
  end

  def period
    stats.period
  end

  # Nil where a source hasn't synced the span before, so a first sync isn't
  # read as growth from nothing.
  def figures
    previous = period.previous
    search_before = search.previous_totals
    [
      Figure.new(
        label: "Views",
        icon: "eye",
        hint: "Human page views in the span; bots are counted apart and left out.",
        current: stats.total(:views),
        previous: stats.total(:views, previous)
      ),
      Figure.new(
        label: "Likes",
        icon: "heart",
        hint: "Likes given in the span; each IP address can like a page once.",
        current: stats.total(:likes),
        previous: stats.total(:likes, previous)
      ),
      Figure.new(
        label: "New subscribers",
        icon: "users",
        hint: "Newsletter sign-ups in the span.",
        current: stats.total(:subscribers),
        previous: stats.total(:subscribers, previous)
      ),
      Figure.new(
        label: "Messages",
        icon: "message-square",
        hint: "Messages sent through the contact form in the span.",
        current: stats.total(:messages),
        previous: stats.total(:messages, previous)
      ),
      Figure.new(
        label: "Entries published",
        icon: "rss",
        hint: "Posts, tutorials, snippets, series, projects and goodies the " \
              "feed dates to the span.",
        current: published.size,
        previous: published(previous).size
      ),
      Figure.new(
        label: "Google clicks",
        icon: "mouse-pointer",
        hint: "Clicks from Google Search results to the blog, as Search Console counts them.",
        current: (search.totals.clicks if search.any?),
        previous: search_before&.clicks
      ),
      Figure.new(
        label: "Google impressions",
        icon: "search",
        hint: "Times a blog page was shown in Google Search results.",
        current: (search.totals.impressions if search.any?),
        previous: search_before&.impressions
      ),
      *engines.flat_map { |engine| engine_figures(engine) },
      Figure.new(
        label: "Google AI impressions",
        icon: "sparkles",
        hint: "Times the blog appeared in an AI Overview or AI Mode answer, from uploads of Search Console's Generative AI report (#{ai.search_type || "none yet"}).",
        current: ai.total,
        previous: ai.previous_total
      ),
      Figure.new(
        label: "Google AI clicks",
        icon: "mouse-pointer",
        hint: "Times someone clicked through from an AI Overview or AI Mode answer, over the days uploaded with clicks (#{ai.search_type || "none yet"}).",
        current: ai.clicks,
        previous: ai.previous_clicks
      ),
      Figure.new(
        label: "Bing AI citations",
        icon: "sparkles",
        hint: "Times Copilot and Bing's AI answers cited the blog, on the days uploaded from AI Performance.",
        current: bing_ai.citations,
        previous: bing_ai.citations(previous)
      ),
      Figure.new(
        label: "Mixpanel visitors",
        icon: "user",
        hint: "Browsers Mixpanel saw in the span, each counted once; readers who block it aren't counted.",
        current: (mixpanel.sessions.active_users if mixpanel.any?),
        previous: (mixpanel.sessions(previous).active_users if mixpanel_before?)
      ),
      Figure.new(
        label: "Mixpanel sessions",
        icon: "activity",
        hint: "Visits Mixpanel recorded, bots left out; readers who block it aren't counted.",
        current: (mixpanel.sessions.sessions if mixpanel.any?),
        previous: (mixpanel.sessions(previous).sessions if mixpanel_before?)
      )
    ]
  end

  def to_csv
    CSV.generate do |csv|
      if period.compare?
        csv << ["Figure", "This span", "Span before", "Change"]
      else
        csv << ["Figure", "This span"]
      end

      figures.each do |figure|
        if figure.current && figure.previous.to_f.positive?
          change = (figure.current - figure.previous).fdiv(figure.previous).round(4)
        end

        if period.compare?
          csv << [figure.label, figure.current, figure.previous, change]
        else
          csv << [figure.label, figure.current]
        end
      end
    end
  end

  def top_pages
    ranked(stats.by_page(:views)).first(TOP)
  end

  def previous_views(kind)
    return unless period.compare?

    if kind == :page
      stats.by_page(:views, period.previous)
    else
      stats.by_country(:views, period.previous)
    end
  end

  def new_entries
    views = stats.by_page(:views)
    published.map do |entry|
      [entry, views.fetch(IndexCoverage.path_of(entry.url), 0)]
    end
  end

  def top_countries
    ranked(stats.by_country(:views).except(BlogStats::UNKNOWN_COUNTRY)).first(TOP)
  end

  def top_queries(engine)
    engine.any? ? engine.top_queries(limit: TOP) : []
  end

  def movers
    period.compare? ? stats.page_changes(limit: TOP) : [[], []]
  end

  def names
    @names ||= FeedEntry.only(:_id, :name).to_h do |entry|
      [IndexCoverage.path_of(entry.url), entry.name]
    end
  end

  private

  def engine_figures(engine)
    name = engine.class::NAME
    before = engine.previous_totals
    [
      Figure.new(
        label: "#{name} clicks",
        icon: "mouse-pointer",
        hint: "Clicks from #{name}'s results to the blog, as its webmaster tools count them.",
        current: (engine.totals.clicks if engine.any?),
        previous: before&.clicks
      ),
      Figure.new(
        label: "#{name} impressions",
        icon: "search",
        hint: "Times a blog page was shown in #{name}'s results.",
        current: (engine.totals.impressions if engine.any?),
        previous: before&.impressions
      )
    ]
  end

  def mixpanel_before?
    mixpanel.any? && mixpanel.previous?
  end

  def published(within = period)
    within.apply_times(FeedEntry, :published_at).order(published_at: :asc).only(:_id, :name, :type, :published_at).to_a
  end

  def ranked(counts)
    counts.reject { |_, count| count.zero? }.sort_by do |key, count|
      [-count, key.to_s]
    end
  end
end
