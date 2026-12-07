# encoding: UTF-8

class PagesByCountry
  Cell = Struct.new(
    :views,
    :likes,
    :signups,
    :mixpanel_views,
    :clicks,
    :impressions,
    :position,
    :views_before,
    keyword_init: true
  )

  def initialize(stats, search:, mixpanel:, only: nil, all: false)
    @stats = stats
    @search = search
    @mixpanel = mixpanel
    @only = only
    @all = all
  end

  def all?
    @all
  end

  # Only what was viewed unless all is asked for, since nearly every cell of
  # the whole grid is empty.
  def pages
    @pages ||= all? ? every_page : every_page.select { |page| countries.any? { |code| viewed?(page, code) } }
  end

  def countries
    @countries ||= all? ? every_country : every_country.select { |code| views.each_value.any? { |codes| codes[code].to_i.positive? } }
  end

  # Crawled pages count even with no views, since a page nobody reads is
  # worth seeing here too. One known only to Mixpanel or Google is left out,
  # as those are mostly mistyped or asset addresses.
  def every_page
    @every_page ||= begin
      known = CrawledPage.pluck(:url).filter_map { |url| IndexCoverage.path_of(url) }
      (known | views.keys | likes.keys).compact.sort_by { |page| [-page_views(page), page] }
    end
  end

  # Views lead, so countries only seen in search don't push readers' own
  # countries out of sight.
  def every_country
    @every_country ||= begin
      totals = Hash.new { |hash, code| hash[code] = [0, 0] }
      cells.each do |(_, code), cell|
        totals[code][0] += cell.views
        totals[code][1] += cell.impressions.to_i
      end
      codes = totals.keys
      codes &= @only if @only
      codes.sort_by { |code| [*totals[code].map(&:-@), code] }
    end
  end

  # Nil where nothing happened, so the many empty ones cost nothing to draw.
  def [](page, country)
    cells[[page, country]]
  end

  def max
    @max ||= cells.each_value.map(&:views).max.to_i
  end

  def any?
    every_country.any?
  end

  private

  def viewed?(page, code)
    count(views, page, code).positive?
  end

  def cells
    @cells ||= begin
      listed = every_page.to_set
      keys.select { |page, _| listed.include?(page) }.index_with { |page, code| cell(page, code) }
    end
  end

  def keys
    blog = [views, likes, views_before || {}].flat_map do |counts|
      counts.flat_map { |page, codes| codes.keys.map { |code| [page, code] } }
    end
    blog | signups.keys | mixpanel_views.to_h.keys | search_rows.to_h.keys
  end

  def cell(page, code)
    found = search_rows&.[]([page, code])
    Cell.new(
      views: count(views, page, code),
      likes: count(likes, page, code),
      signups: signups.fetch([page, code], 0),
      mixpanel_views: mixpanel_views&.fetch([page, code], 0),
      clicks: (found&.clicks.to_i if search_rows),
      impressions: (found&.impressions.to_i if search_rows),
      position: found&.position,
      views_before: (count(views_before, page, code) if views_before)
    )
  end

  def count(counts, page, code)
    counts.dig(page, code).to_i
  end

  def page_views(page)
    views.fetch(page, {}).values.sum
  end

  def views
    @views ||= @stats.by_page_and_country(:views).to_h
  end

  def likes
    @likes ||= @stats.by_page_and_country(:likes).to_h
  end

  # Another country's views aren't this cell's past.
  def views_before
    period = @stats.period
    return if !period.compare? || period.compare_countries?

    @views_before ||= @stats.by_page_and_country(:views, period.previous).to_h
  end

  def signups
    @signups ||= begin
      period = @stats.period
      dates = period.from.in_time_zone.beginning_of_day..period.to.in_time_zone.end_of_day
      NewsletterSubscriber.where(subscribed_at: dates, :source_page.ne => nil)
        .pluck(:source_page, :country)
        .map { |page, code| [page, CountryCodes.normalise(code)] }
        .tally
    end
  end

  # Nil until a source has synced, so it doesn't read as having seen nobody.
  def mixpanel_views
    return unless @mixpanel.any?

    @mixpanel_views ||= @mixpanel.pages_by_country
  end

  def search_rows
    return unless @search.any?

    @search_rows ||= @search.pages_by_country
  end
end
