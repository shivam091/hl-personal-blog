# encoding: UTF-8

module Yandex
  # Pages and queries go back only two weeks and take no range, so each run
  # copies all of it again and updates the figures Yandex revised.
  class PerformanceSyncService
    extend Callable

    # The site's totals do take a range; wider than the two weeks, so a few
    # missed runs leave no gap in them.
    SITE_DAYS = 28
    SITE_INDICATORS = %w[TOTAL_SHOWS TOTAL_CLICKS AVG_SHOW_POSITION AVG_CLICK_POSITION].freeze
    # The most Yandex gives at a time.
    PAGE_SIZE = 500
    # A page's queries take a call each, so only the most shown are asked about.
    MAX_PAGES = 25
    DEVICES = {"DESKTOP" => "Desktop", "MOBILE" => "Mobile", "TABLET" => "Tablet"}.freeze
    # Yandex filters by country but never says which one a figure is from, so
    # each is asked for by its number in Yandex's list of regions: where the
    # blog is read most, and where Yandex is used most.
    COUNTRIES = {
      "IN" => 994, "US" => 84, "BR" => 94, "PK" => 10102, "ID" => 10095, "GB" => 102, "DE" => 96, "VN" => 10093, "ZA" => 10021,
      "PH" => 10108, "BD" => 10091, "MX" => 20271, "AR" => 93, "CO" => 21191,
      "RU" => 225, "BY" => 149, "KZ" => 159, "UZ" => 171, "TR" => 983
    }.freeze

    def initialize(options = {})
      options.assert_valid_keys(:client, :today)
      @client = options.fetch(:client) { ApiClient.new }
      @today = options.fetch(:today) { Date.current }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("yandex/performance") do
        @site = SiteStatus.check(@client)
        Stat::REPORTS.each do |report|
          Stat.sync(rows_for(report), result, scope: Stat.where(report: report))
        # One refused report shouldn't cost the others.
        rescue ApiClient::Error => e
          result.errors << "Yandex #{report} stats: #{e.message}"
        end
      end
      result.errors << "Yandex performance: another sync is already running, so this one was skipped" unless synced
      # A setup problem fails every report alike; one line says it.
      result.errors.uniq! { |error| error.sub(/\AYandex \w+ stats: /, "") }
      result
    end

    private

    def rows_for(report)
      case report
      when "site" then site_rows { page_entries }
      when "device" then DEVICES.flat_map { |indicator, device| device_rows(indicator, device) }
      when "page" then page_entries.flat_map { |entry| rows(entry, report: report, **page_names(entry)) }
      when "query" then entries("QUERY").flat_map { |entry| rows(entry, report: report, query: name_of(entry)) }
      when "country" then country_rows
      when "query_page" then query_page_rows
      end
    end

    def device_rows(indicator, device)
      filter = {device_type_indicator: indicator}
      site_rows(report: "device", device: device, **filter) { entries("URL", **filter) }
    end

    # Yandex can have a new site's pages before its totals, and waiting for
    # those would leave out days it already has figures for.
    def site_rows(report: "site", device: nil, **filter)
      indicators = @client.get("search-queries/all/history", query_indicator: SITE_INDICATORS,
        date_from: site_since(report).iso8601, date_to: @today.iso8601, **filter)["indicators"] || {}
      by_date(indicators.flat_map { |field, days| Array(days).map { |day| day.merge("field" => field) } }).map do |date, values|
        {
          date: date, report: report, device: device,
          clicks: values["TOTAL_CLICKS"].to_i, impressions: values["TOTAL_SHOWS"].to_i,
          position: position(values["AVG_SHOW_POSITION"]), click_position: position(values["AVG_CLICK_POSITION"])
        }
      end
    rescue ApiClient::NotReady => e
      raise unless @site.excuses?(e)

      added_up(yield, report: report, device: device)
    end

    # Yandex can take weeks to give a new site's totals, longer than SITE_DAYS
    # reaches, so until the domain's first day is held they're asked for from it.
    def site_since(report)
      usual = @today - SITE_DAYS
      live = HistorySyncService::LIVE_SINCE
      Stat.where(report: report, date: live).exists? ? usual : [usual, live].min
    end

    # A day left out of the site's totals would read as one that wasn't
    # synced, even if nothing was shown on it.
    def added_up(pages, **names)
      days = pages.flat_map { |page| by_date(page["statistics"]).to_a }.group_by(&:first)
      days.map do |date, figures|
        values = figures.map(&:last)
        shown = values.sum { |value| value["IMPRESSIONS"].to_i }
        # Yandex's own average is over showings, not pages.
        places = values.sum { |value| value["POSITION"].to_f * value["IMPRESSIONS"].to_i }
        {
          date: date, clicks: values.sum { |value| value["CLICKS"].to_i }, impressions: shown,
          position: (position(places / shown) if shown.positive?), **names
        }
      end
    end

    # By page, as Yandex gives a country's figures only for pages or queries.
    def country_rows
      COUNTRIES.flat_map do |code, region|
        entries("URL", region_ids: [region]).flat_map { |entry| rows(entry, report: "country", country: code, **page_names(entry)) }
      end
    end

    # Asked for by the page's name just as Yandex gave it, since only an
    # exact match keeps out the pages whose addresses start the same.
    def query_page_rows
      page_entries.max_by(MAX_PAGES) { |entry| impressions(entry) }.flat_map do |page|
        filter = {text_filters: [{text_indicator: "URL", operation: "TEXT_MATCH", value: name_of(page)}]}
        entries("QUERY", filters: filter).flat_map { |entry| rows(entry, report: "query_page", query: name_of(entry), **page_names(page)) }
      end
    end

    def rows(entry, **names)
      return [] if name_of(entry).blank?

      by_date(entry["statistics"]).filter_map do |date, values|
        # Yandex lists every day of the two weeks, most of them empty.
        next unless values["IMPRESSIONS"].to_i.positive?

        {
          date: date, clicks: values["CLICKS"].to_i, impressions: values["IMPRESSIONS"].to_i,
          position: position(values["POSITION"]), demand: values["DEMAND"]&.to_i, **names
        }
      end
    end

    # Kept for the run, since the pages to ask queries for come from it too.
    def page_entries
      @page_entries ||= entries("URL")
    end

    def entries(indicator, **filter)
      found = []
      loop do
        answer = @client.post("query-analytics/list", text_indicator: indicator, offset: found.size, limit: PAGE_SIZE, **filter)
        batch = Array(answer["text_indicator_to_statistics"])
        found.concat(batch)
        return found if batch.empty? || found.size >= answer["count"].to_i
      end
    end

    def impressions(entry)
      Array(entry["statistics"]).sum { |figure| (figure["field"] == "IMPRESSIONS") ? figure["value"].to_i : 0 }
    end

    def name_of(entry)
      entry.dig("text_indicator", "value")
    end

    def page_names(entry)
      page = absolute(name_of(entry).to_s)
      {page: page, page_path: IndexCoverage.path_of(page)}
    end

    # Yandex sends one figure per row, so a day's are gathered back together.
    def by_date(figures)
      Array(figures).each_with_object({}) do |figure, days|
        date = ApiClient.parse_date(figure["date"])
        (days[date] ||= {})[figure["field"]] = figure["value"] if date
      end
    end

    def position(value)
      value.to_f if value.to_f.positive?
    end

    # The docs don't say whether a page comes with its host, so either does.
    def absolute(url)
      url.start_with?("/") ? "#{Blog.url}#{url}" : url
    end
  end
end
