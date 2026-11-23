# encoding: UTF-8

require "csv"

module Bing
  # UrlInfo is overwritten by every check, so without a copy per day there's
  # no telling when a page went from not crawled to crawled, or how its crawl
  # date moved.
  class UrlInfoSnapshot
    include Mongoid::Document

    # Beside UrlInfo, apart from the blog's live database, so a history that
    # grows every day can't crowd it out of its storage (see
    # config/mongoid.yml).
    store_in client: :bing, collection: "bing_url_info_snapshots"

    FIGURES = %w[url fetched_at http_status last_crawled_at discovered_at document_size anchor_count child_url_count is_page error].freeze
    # A quarter is long enough to see a new post go from discovered to
    # crawled, and short enough that a day's bar stays wide enough to read.
    CHART_DAYS = 90

    belongs_to :crawled_page

    # The check's own day, so a page checked twice in a day keeps its last
    # answer instead of piling up.
    field :date, type: Date
    field :url, type: String
    field :fetched_at, type: Time
    field :http_status, type: Integer
    field :last_crawled_at, type: Time
    field :discovered_at, type: Time
    field :document_size, type: Integer
    field :anchor_count, type: Integer
    field :child_url_count, type: Integer
    field :is_page, type: Boolean
    field :error, type: String
    # Stored rather than worked out again, so a later change to what a state
    # means doesn't rewrite what the page was judged as then.
    field :state, type: String

    index({crawled_page_id: 1, date: 1}, {unique: true})
    index({date: 1})

    def to_s
      url
    end

    class << self
      # A page checked again the same day has to replace its answer, not fail
      # on the unique index, and each figure has to keep its field's type.
      def record(info)
        return unless info.crawled_page_id && info.fetched_at

        attributes = new(crawled_page_id: info.crawled_page_id, date: info.fetched_at.in_time_zone.to_date, state: info.state,
          **FIGURES.index_with { |field| info[field] }).attributes.except("_id")
        collection.update_one(attributes.slice("crawled_page_id", "date"), {"$set" => attributes}, upsert: true)
      end

      # The current answers become day one, so the history doesn't start
      # empty until the next batch; a day already kept is the same answer,
      # so running it again changes nothing.
      def seed
        UrlInfo.where(:fetched_at.ne => nil).each { |info| record(info) }.size
      end

      def history(crawled_page_id)
        where(crawled_page_id: crawled_page_id).order(date: :asc)
      end

      # Each page counts as its latest check by that day found it, since a
      # day's checks cover only that day's batch and the other pages still
      # stand as last found. Days before the first check are left out rather
      # than shown as none.
      def daily_states(until_date: Time.zone.today, days: CHART_DAYS)
        snapshots = where(:date.lte => until_date).order(date: :asc).only(:crawled_page_id, :date, :state).to_a
        return {dates: [], states: {}} if snapshots.empty?

        dates = ([until_date - days + 1, snapshots.first.date].max..until_date).to_a
        latest = {}
        pending = snapshots.each
        tallies = dates.map do |date|
          loop do
            break if pending.peek.date > date

            snapshot = pending.next
            latest[snapshot.crawled_page_id] = snapshot.state
          end
          latest.values.tally
        end
        {dates: dates, states: UrlInfo::STATES.keys.index_with { |state| tallies.map { |tally| tally.fetch(state, 0) } }}
      end

      def to_csv(snapshots)
        CSV.generate do |csv|
          csv << ["Date", "URL", "State", "HTTP status", "Last crawled", "Discovered", "Size (bytes)", "Anchors", "Child URLs", "Fetched", "Error"]
          snapshots.each do |snapshot|
            csv << [snapshot.date.iso8601, snapshot.url, UrlInfo::STATES.fetch(snapshot.state).first, snapshot.http_status,
              snapshot.last_crawled_at&.utc&.iso8601, snapshot.discovered_at&.utc&.iso8601, snapshot.document_size, snapshot.anchor_count,
              snapshot.child_url_count, snapshot.fetched_at&.utc&.iso8601, snapshot.error]
          end
        end
      end
    end
  end
end
