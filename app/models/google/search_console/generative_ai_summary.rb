# encoding: UTF-8

module Google
  module SearchConsole
    # Uploads are kept per search type, and Google doesn't say whether one
    # type's impressions are also another's, so adding them up could count one
    # twice. One type, web where there is any, stands for them instead.
    class GenerativeAiSummary
      # Google shows the report's last few days within a day or two, so an
      # upload reaching no closer than this is one worth making again.
      STALE_DAYS = 10
      METRIC = DailyReport::Metric.new(
        field: :ai_impressions,
        label: "AI impressions",
        format: :count,
        icon: "sparkles",
        hint: "How often the blog appeared in an AI Overview or AI Mode answer, from uploads of Search Console's Generative AI report."
      )
      CLICKS_METRIC = DailyReport::Metric.new(
        field: :ai_clicks,
        label: "AI clicks",
        format: :count,
        icon: "mouse-pointer",
        hint: "How often someone clicked through to the blog from an AI Overview or AI Mode answer, over the days uploaded with clicks."
      )
      # Named for the engine, as they stand in tables beside other engines'.
      HEADINGS = ["Google AI impressions", "Google AI clicks"].freeze

      attr_reader :period, :search_type

      def initialize(period, search_type: GenerativeAiStat.search_types.first)
        @period = period
        @search_type = search_type
      end

      def any?
        search_type.present?
      end

      # None, rather than zero, while no uploaded day falls in the period,
      # so a gap in the uploads doesn't read as the blog being shown nowhere.
      def total(within = period)
        days = by_date(within)
        days.values.sum if days.any?
      end

      # Only with days uploaded from before the period compared with, since
      # one before the first upload would read as a jump from nothing. Never
      # against another country, since Google doesn't split days by one.
      def previous_total
        total(period.previous) if previous_uploaded?
      end

      # None, too, for days from an export made before Google counted clicks, so
      # they don't read as days no one clicked.
      def clicks(within = period)
        days = clicks_by_date(within)
        days.values.sum if days.any?
      end

      # Clicks came to the exports later than impressions, so days uploaded
      # without them would read as a jump from nothing.
      def previous_clicks
        return unless previous_uploaded?

        since_then = stats.where(:clicks.ne => nil, :date.lte => period.previous.from)
        clicks(period.previous) if since_then.exists?
      end

      def previous_uploaded?
        any? &&
          !period.compare_countries? &&
          stats.where(:date.lte => period.previous.from).exists?
      end

      # None for a day not uploaded so a gap isn't drawn as a drop to zero.
      def daily(within = period)
        days = by_date(within)
        (within.from..within.to).map { |day| days[day] }
      end

      def daily_clicks(within = period)
        days = clicks_by_date(within)
        (within.from..within.to).map { |day| days[day] }
      end

      def by_date(within = period)
        figures_by_date(within).transform_values(&:first)
      end

      def clicks_by_date(within = period)
        figures_by_date(within).transform_values(&:last).compact
      end

      # As dates, since MongoDB gives the least and greatest of them back as
      # midnight UTC times, which would print with a time and zone.
      def first_day
        stats.min(:date)&.to_date if any?
      end

      def last_day
        stats.max(:date)&.to_date if any?
      end

      # From the breakdowns rather than the days, since every upload stamps
      # them while a day it leaves unchanged stays as it was.
      def uploaded_at
        return unless any?

        upload&.uploaded_at ||
          (rows.order(_id: :desc).first || stats.order(_id: :desc).first)&.id&.generation_time&.in_time_zone
      end

      def stale?(today: Date.current)
        any? && last_day < today - STALE_DAYS
      end

      # Google's breakdown totals cover the last upload's whole range with no
      # days, so they can't follow a period.
      def covered
        upload&.range
      end

      # Dated, as the columns beside them are the period's. None before any
      # upload.
      def csv_headings
        return [] unless covered

        range = "#{covered.begin.iso8601} to #{covered.end.iso8601}"
        HEADINGS.map { |heading| "#{heading} #{range}" }
      end

      def upload
        return @upload if defined?(@upload)

        @upload = (GenerativeAiRow.latest(search_type) if any?)
      end

      # By path, as every other page figure is kept, so the two line up.
      def pages
        @pages ||= summed("pages", :impressions)
      end

      def page_clicks
        return @page_clicks if defined?(@page_clicks)

        @page_clicks = known_clicks("pages")
      end

      # By alpha-2 code, as every other country figure is kept. A country
      # Google names some new way has no code to line up with, so it's left
      # out.
      def countries
        @countries ||= summed("countries", :impressions)
      end

      def country_clicks
        return @country_clicks if defined?(@country_clicks)

        @country_clicks = known_clicks("countries")
      end

      def devices
        @devices ||= summed("devices", :impressions)
      end

      def device_clicks
        return @device_clicks if defined?(@device_clicks)

        @device_clicks = known_clicks("devices")
      end

      private

      def stats
        GenerativeAiStat.where(search_type: search_type)
      end

      def rows
        GenerativeAiRow.of(upload)
      end

      def figures_by_date(within)
        return {} unless any?

        (@figures_by_date ||= {})[within.key] ||= within.apply(stats).pluck(:date, :impressions, :clicks).to_h do |date, *figures|
          [date, figures]
        end
      end

      def breakdown_rows(breakdown)
        (@breakdown_rows ||= {})[breakdown] ||= rows.where(breakdown: breakdown).only(:label, :country, :impressions, :clicks).to_a
      end

      def summed(breakdown, figure)
        breakdown_rows(breakdown).each_with_object(Hash.new(0)) do |row, sums|
          key = case breakdown
          when "pages" then IndexCoverage.path_of(row.label)
          when "countries" then row.country
          else row.label.capitalize
          end
          sums[key] += row.public_send(figure).to_i if key
        end
      end

      # None for an upload from before Google counted clicks, so its pages don't
      # read as never clicked.
      def known_clicks(breakdown)
        summed(breakdown, :clicks) if breakdown_rows(breakdown).any?(&:clicks)
      end
    end
  end
end
