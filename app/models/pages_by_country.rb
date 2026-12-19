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
    :yandex_clicks,
    :yandex_impressions,
    :views_before,
    keyword_init: true
  )

  def initialize(stats, search:, yandex:, mixpanel:, only: nil, all: false)
    @stats = stats
    @search = search
    @mixpanel = mixpanel
    @yandex = yandex
    @only = only
    @all = all
  end

  def all?
    @all
  end

  # Only what was viewed unless all is asked for, since nearly every cell of
  # the whole grid is empty.
  def pages
    @pages ||= if all?
      every_page
    else
      every_page.select { |page| countries.any? { |code| viewed?(page, code) } }
    end
  end

  def countries
    @countries ||= if all?
      every_country
    else
      every_country.select do |code|
        views.each_value.any? { |codes| codes[code].to_i.positive? }
      end
    end
  end

  # Sitemap pages count even with no views, since a page nobody reads is
  # worth seeing here too. One known only to Mixpanel or Google is left out,
  # as those are mostly mistyped or asset addresses.
  def every_page
    @every_page ||= begin
      known = SitemapPage.pluck(:url).filter_map do |url|
        IndexCoverage.path_of(url)
      end
      (known | views.keys | likes.keys).compact.sort_by do |page|
        [-page_views(page), page]
      end
    end
  end

  # Views lead, so countries only seen in search don't push readers' own
  # countries out of sight.
  def every_country
    @every_country ||= begin
      totals = Hash.new { |hash, code| hash[code] = [0, 0] }
      cells.each do |(_, code), cell|
        totals[code][0] += cell.views
        totals[code][1] += cell.impressions.to_i + cell.yandex_impressions.to_i
      end
      codes = totals.keys
      codes &= @only if @only
      codes.select! do |code|
        CountryCodes.covers?(@stats.excluded_country, code)
      end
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
      keys.select { |page, _| listed.include?(page) }.index_with do |page, code|
        cell(page, code)
      end
    end
  end

  def keys
    blog = [views, likes, views_before || {}].flat_map do |counts|
      counts.flat_map { |page, codes| codes.keys.map { |code| [page, code] } }
    end
    blog | signups.keys | mixpanel_views.to_h.keys | search_rows.to_h.keys | yandex_rows.to_h.keys
  end

  def cell(page, code)
    found = search_rows&.[]([page, code])
    yandex = yandex_rows&.[]([page, code])
    Cell.new(
      views: count(views, page, code),
      likes: count(likes, page, code),
      signups: signups.fetch([page, code], 0),
      mixpanel_views: mixpanel_views&.fetch([page, code], 0),
      clicks: (found&.clicks.to_i if search_rows),
      impressions: (found&.impressions.to_i if search_rows),
      position: found&.position,
      yandex_clicks: (yandex&.clicks.to_i if yandex_rows),
      yandex_impressions: (yandex&.impressions.to_i if yandex_rows),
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
      period.apply_times(NewsletterSubscriber.where(:source_page.ne => nil), :subscribed_at)
        .pluck(:source_page, :country)
        .map { |page, code| [page, CountryCodes.normalise(code)] }
        .tally
    end
  end

  # Nil until a source has synced, so it doesn't read as having seen nobody.
  # Kept even when nil, as every cell asks and each check is a query.
  def mixpanel_views
    return @mixpanel_views if defined?(@mixpanel_views)

    @mixpanel_views = (@mixpanel.pages_by_country if @mixpanel.any?)
  end

  def yandex_rows
    return @yandex_rows if defined?(@yandex_rows)

    @yandex_rows = (@yandex.pages_by_country if @yandex.any?)
  end

  def search_rows
    return @search_rows if defined?(@search_rows)

    @search_rows = (@search.pages_by_country if @search.any?)
  end
end
