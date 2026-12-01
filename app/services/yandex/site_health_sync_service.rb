# encoding: UTF-8

module Yandex
  class SiteHealthSyncService
    extend Callable
    include SampleLists

    DAYS = 90
    # Yandex gives the quality index for the past year.
    QUALITY_DAYS = 365
    # The most Yandex gives at a time, and plenty of examples to look through.
    MAX_LINKS = 100
    CODES = {
      "HTTP_2XX" => :code_2xx,
      "HTTP_3XX" => :code_3xx,
      "HTTP_4XX" => :code_4xx,
      "HTTP_5XX" => :code_5xx,
      "OTHER" => :other_codes
    }.freeze
    EVENTS = {
      "APPEARED_IN_SEARCH" => :appeared,
      "REMOVED_FROM_SEARCH" => :removed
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

      synced = SyncLock.hold("yandex/site_health") do
        @site = SiteStatus.check(@client)
        @days = Hash.new { |days, date| days[date] = {date: date} }
        attempt("pages in search", result) do
          add(:in_search, @client.get("search-urls/in-search/history", **range)["history"])
        end
        attempt("search events", result) do
          add_all(EVENTS, @client.get("search-urls/events/history", **range))
        end
        attempt("crawling", result) do
          add_all(CODES, @client.get("indexing/history", **range))
        end
        attempt("quality index", result) do
          add(:quality_index, @client.get("sqi-history", **range(QUALITY_DAYS))["points"])
        end
        attempt("external links", result) do
          add_all({"LINKS_TOTAL_COUNT" => :external_links}, @client.get("links/external/history", indicator: "LINKS_TOTAL_COUNT"))
        end
        attempt("broken link counts", result) do
          add_broken_links(@client.get("links/internal/broken/history", **range))
        end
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
      result.errors << "Yandex #{name}: #{e.message}" unless @site.excuses?(e)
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
      fields.each do |indicator, field|
        add(field, answer.dig("indicators", indicator))
      end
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
      figures = {
        in_search: "searchable_pages_count",
        excluded_pages: "excluded_pages_count",
        quality_index: "sqi"
      }
        .transform_values { |name| summary[name]&.to_i }.compact
      @days[@today].merge!(figures) if figures.any?
    end

    def sync_problems(result)
      problems = @client.get("diagnostics")["problems"] || {}
      return if problems.empty?

      stored = stored_by(SiteProblem, :code)
      kept = problems.map do |code, problem|
        found = stored[[code]]
        save(
          found,
          result,
          severity: problem["severity"],
          state: problem["state"],
          changed_at: ApiClient.parse_time(problem["last_state_update"])&.floor(3),
          unlisted_on: nil
        )
        found.id
      end
      unlist(SiteProblem, kept, result)
    end

    # Yandex gives only examples, so one missing from its answer may still
    # link here and isn't marked.
    def sync_backlinks(result)
      stored = stored_by(Backlink, :source_url, :destination_url)
      Array(@client.get("links/external/samples", limit: MAX_LINKS)["links"]).each do |link|
        save(
          stored[[link["source_url"], link["destination_url"]]],
          result,
          discovered_on: ApiClient.parse_date(link["discovery_date"]),
          last_crawled_on: ApiClient.parse_date(link["source_last_access_date"])
        )
      end
    end

    # A list each, since a link doesn't say what's wrong with it. An empty
    # answer counts, as mending every link is what empties it, and a site with
    # no data yet is refused instead.
    def sync_broken_links(result)
      listed = BrokenLink::REASONS.keys.index_with do |reason|
        Array(@client.get("links/internal/broken/samples", indicator: reason, limit: MAX_LINKS)["links"])
      end
      stored = stored_by(BrokenLink, :source_url, :destination_url, :reason)
      kept = listed.flat_map do |reason, links|
        links.map do |link|
          found = stored[[link["source_url"], link["destination_url"], reason]]
          save(
            found,
            result,
            discovered_on: ApiClient.parse_date(link["discovery_date"]),
            last_crawled_on: ApiClient.parse_date(link["source_last_access_date"]),
            unlisted_on: nil
          )
          found.id
        end
      end
      unlist(BrokenLink, kept, result)
    end

    # An address with a trailing slash may redirect to the one without, so
    # treating them as one would mix their answers. One that always answered
    # fine isn't kept, or every crawled page would be.
    def sync_crawl_problems(result)
      latest = samples("indexing/samples").group_by { |crawl| crawl["url"] }
        .transform_values do |found|
          found.max_by do |crawl|
            ApiClient.parse_time(crawl["access_date"]) || Time.at(0)
          end
        end
      stored = stored_by(CrawlProblem, :url)
      latest.each do |url, crawl|
        found = stored[[url]]
        next if found.new_record? && !CrawlProblem.problem?(crawl["http_code"])

        save(found, result, http_status: crawl["http_code"], crawled_at: ApiClient.parse_time(crawl["access_date"])&.floor(3))
      end
    end

    def unlist(model, kept, result)
      result.updated += model.listed.where(:_id.nin => kept).update_all(unlisted_on: @today).modified_count
    end

    # Loaded at once, since a lookup each would be a query per row. One not
    # stored yet is kept once built, so a row listed twice is saved once.
    def stored_by(model, *keys)
      records = Hash.new do |built, values|
        built[values] = model.new(keys.zip(values).to_h)
      end
      model.each { |record| records[keys.map { |key| record[key] }] = record }
      records
    end

    def save(record, result, attributes)
      record.assign_attributes(attributes)
      return result.unchanged += 1 unless record.new_record? || record.changed?

      outcome = record.new_record? ? :created : :updated
      if record.save
        result[outcome] += 1
      else
        result.errors << "#{record.class.model_name.human}: #{record.errors.full_messages.to_sentence}"
      end
    end
  end
end
