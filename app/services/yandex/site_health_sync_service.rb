# encoding: UTF-8

module Yandex
  class SiteHealthSyncService
    include SampleLists

    DAYS = 90
    # Yandex gives the quality index for the past year.
    QUALITY_DAYS = 365
    # The most Yandex gives at a time, and plenty of examples to look through.
    MAX_LINKS = 100
    CODES = {"HTTP_2XX" => :code_2xx, "HTTP_3XX" => :code_3xx, "HTTP_4XX" => :code_4xx, "HTTP_5XX" => :code_5xx, "OTHER" => :other_codes}.freeze
    EVENTS = {"APPEARED_IN_SEARCH" => :appeared, "REMOVED_FROM_SEARCH" => :removed}.freeze

    class << self
      def call(...)
        new(...).call
      end
    end

    def initialize(options = {})
      options.assert_valid_keys(:client, :today)
      @client = options.fetch(:client) { ApiClient.new }
      @today = options.fetch(:today) { Date.current }
    end

    def call
      result = SyncResult.empty
      problem = @client.setup_problem
      return result.tap { result.errors << problem } if problem

      synced = SyncLock.hold("yandex/site_health") do
        @days = Hash.new { |days, date| days[date] = {date: date} }
        attempt("pages in search", result) { add(:in_search, @client.get("search-urls/in-search/history", **range)["history"]) }
        attempt("search events", result) { add_all(EVENTS, @client.get("search-urls/events/history", **range)) }
        attempt("crawling", result) { add_all(CODES, @client.get("indexing/history", **range)) }
        attempt("quality index", result) { add(:quality_index, @client.get("sqi-history", **range(QUALITY_DAYS))["points"]) }
        attempt("external links", result) do
          add_all({"LINKS_TOTAL_COUNT" => :external_links}, @client.get("links/external/history", indicator: "LINKS_TOTAL_COUNT"))
        end
        attempt("broken link counts", result) { add_broken_links(@client.get("links/internal/broken/history", **range)) }
        attempt("summary", result) { add_summary(@client.get("summary")) }
        HealthDay.sync(@days.values, result)
        attempt("problems", result) { sync_problems(result) }
        attempt("backlinks", result) { sync_backlinks(result) }
        attempt("broken links", result) { sync_broken_links(result) }
        attempt("crawled pages", result) { sync_crawl_problems(result) }
      end
      result.errors << "Yandex site health: another sync is already running, so this one was skipped" unless synced
      # A new site has no data under most of these; one line says it.
      result.errors.uniq! { |error| error.sub(/\AYandex [a-z ]+: /, "") }
      result
    end

    private

    # One refused figure shouldn't cost the others.
    def attempt(name, result)
      yield
    rescue ApiClient::Error => e
      result.errors << "Yandex #{name}: #{e.message}"
    end

    def range(days = DAYS)
      {date_from: (@today - days).iso8601, date_to: @today.iso8601}
    end

    def add(field, points)
      Array(points).each do |point|
        date = ApiClient.parse_date(point["date"])
        @days[date][field] = point["value"].to_i if date && point["value"]
      end
    end

    def add_all(fields, answer)
      fields.each { |indicator, field| add(field, answer.dig("indicators", indicator)) }
    end

    # Yandex counts them apart by what's wrong; one figure a day says whether
    # there are more to mend.
    def add_broken_links(answer)
      points = (answer["indicators"] || {}).values_at(*BrokenLink::REASONS.keys).flatten.compact
      points.group_by { |point| ApiClient.parse_date(point["date"]) }.each do |date, found|
        @days[date][:broken_links] = found.sum { |point| point["value"].to_i } if date
      end
    end

    # Dated today, as Yandex gives it only as it stands.
    def add_summary(summary)
      figures = {in_search: "searchable_pages_count", excluded_pages: "excluded_pages_count", quality_index: "sqi"}
        .transform_values { |name| summary[name]&.to_i }.compact
      @days[@today].merge!(figures) if figures.any?
    end

    def sync_problems(result)
      problems = @client.get("diagnostics")["problems"] || {}
      problems.each do |code, problem|
        save(SiteProblem.find_or_initialize_by(code: code), result, severity: problem["severity"], state: problem["state"],
          changed_at: ApiClient.parse_time(problem["last_state_update"])&.floor(3))
      end
      SiteProblem.where(:code.nin => problems.keys).delete_all if problems.any?
    end

    # Links Yandex no longer lists go, except when it lists none at all,
    # which a new site or a hiccup answers too.
    def sync_backlinks(result)
      kept = Array(@client.get("links/external/samples", limit: MAX_LINKS)["links"]).map do |link|
        found = Backlink.find_or_initialize_by(source_url: link["source_url"], destination_url: link["destination_url"])
        save(found, result, discovered_on: ApiClient.parse_date(link["discovery_date"]), last_crawled_on: ApiClient.parse_date(link["source_last_access_date"]))
        found.id
      end
      Backlink.where(:_id.nin => kept).delete_all if kept.any?
    end

    # A list each, since a link doesn't say what's wrong with it. An empty
    # answer does clear them, unlike the backlinks', as mending every link is
    # what empties it, and a site with no data yet is refused instead.
    def sync_broken_links(result)
      listed = BrokenLink::REASONS.keys.index_with { |reason| Array(@client.get("links/internal/broken/samples", indicator: reason, limit: MAX_LINKS)["links"]) }
      kept = listed.flat_map do |reason, links|
        links.map do |link|
          found = BrokenLink.find_or_initialize_by(source_url: link["source_url"], destination_url: link["destination_url"], reason: reason)
          save(found, result, discovered_on: ApiClient.parse_date(link["discovery_date"]), last_crawled_on: ApiClient.parse_date(link["source_last_access_date"]))
          found.id
        end
      end
      BrokenLink.where(:_id.nin => kept).delete_all
    end

    # An address with a trailing slash may redirect to the one without, so
    # treating them as one would mix their answers. A hiccup can also answer
    # with no crawls, and clearing on that would lose every problem.
    def sync_crawl_problems(result)
      crawls = samples("indexing/samples")
      return if crawls.empty?

      latest = crawls.group_by { |crawl| crawl["url"] }
        .transform_values { |found| found.max_by { |crawl| ApiClient.parse_time(crawl["access_date"]) || Time.at(0) } }
      kept = latest.filter_map do |url, crawl|
        next unless CrawlProblem.problem?(crawl["http_code"])

        found = CrawlProblem.find_or_initialize_by(url: url)
        save(found, result, http_status: crawl["http_code"], crawled_at: ApiClient.parse_time(crawl["access_date"])&.floor(3))
        found.id
      end
      CrawlProblem.where(:_id.nin => kept).delete_all
    end

    def save(record, result, attributes)
      record.assign_attributes(attributes)
      return result.unchanged += 1 unless record.new_record? || record.changed?

      outcome = record.new_record? ? :created : :updated
      record.save ? result[outcome] += 1 : result.errors << "#{record.class.model_name.human}: #{record.errors.full_messages.to_sentence}"
    end
  end
end
