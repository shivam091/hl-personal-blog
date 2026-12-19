# encoding: UTF-8

module Google
  module SearchConsole
    # Uploaded rather than synced, since Google offers the Generative AI
    # report through no API.
    class GenerativeAiController < ApplicationController
      helper_method :unsettled_from
      BREAKDOWNS = {
        "pages" => ["Pages", "Page"],
        "countries" => ["Countries", "Country"],
        "devices" => ["Devices", "Device"],
        "dates" => ["Dates", "Date"]
      }.freeze
      SORT_COLUMNS = {
        "impressions" => "desc",
        "clicks" => "desc",
        "label" => "asc"
      }.freeze
      COUNTRY_SORT_COLUMNS = {
        "impressions" => "desc",
        "clicks" => "desc",
        "country" => "asc"
      }.freeze
      DATE_SORT_COLUMNS = {
        "date" => "desc",
        "impressions" => "desc",
        "clicks" => "desc"
      }.freeze

      TOP_PAGES = 10
      # Coloured as Search performance's, so a figure reads the same on both.
      METRICS = [
        DailyReport::Metric.new(
          field: :clicks,
          color: "#1d4ed8",
          label: "AI clicks",
          format: :count,
          icon: "mouse-pointer",
          hint: "How often someone clicked through to the blog from an AI Overview or AI Mode answer, over the days uploaded with clicks."
        ),
        DailyReport::Metric.new(
          field: :impressions,
          color: "#86198f",
          label: "AI impressions",
          format: :count,
          icon: "sparkles",
          hint: "How often the blog appeared in an AI Overview or AI Mode answer, as Search Console's Generative AI report counts it for the whole site."
        ),
        DailyReport::Metric.new(
          field: :ctr,
          color: "#0e8aa6",
          label: "AI CTR",
          format: :percent,
          icon: "trending-up",
          hint: "Click-through rate: AI clicks ÷ AI impressions, over the days uploaded with clicks."
        )
      ].freeze
      # Worked out when shown rather than stored, so a row filter on it
      # matches the figure the table shows.
      CTR_EXPRESSION = {"$cond" => [{"$gt" => ["$impressions", 0]}, {"$divide" => ["$clicks", "$impressions"]}, nil]}.freeze
      # Apart from BREAKDOWNS, whose pairs are read as label and heading.
      BREAKDOWN_DESCRIPTIONS = {
        "pages" => "Which pages Google linked from its AI answers.",
        "countries" => "Where those seeing the AI answers were.",
        "devices" => "AI impressions and clicks on desktop, mobile and tablet.",
        "dates" => "The AI figures day by day, which follow the period picked."
      }.freeze
      # Only what Search Console's own reports split the same way can be set
      # beside them.
      SEARCH_BREAKDOWNS = %w[pages countries].freeze
      LIST_LAYOUT = "search_console_generative_ai"

      class << self
        # Every column any breakdown shows, once, so one layout covers the
        # whole report. The breakdown's own column stands as one, since it
        # differs from tab to tab and names each row.
        def layout_columns
          {
            "breakdown" => {label: "Breakdown", required: true},
            "clicks" => {label: "Clicks", sort: "desc"},
            "impressions" => {label: "Impressions", sort: "desc"},
            "ctr" => {label: "CTR"},
            "share" => {label: "Share of AI"},
            "search_impressions" => {label: "Search impressions"},
            "ai_share" => {label: "AI share"}
          }
        end
      end

      SearchType = Struct.new(:value, :default) do
        def query
          value == default ? {} : {type: value}
        end
      end

      def index
        @layout = list_layout
        types = GenerativeAiStat.search_types
        @search_types = types
        @search_type = SearchType.new(
          params[:type].presence_in(types) || types.first,
          types.first
        )
        @breakdown = params[:breakdown].presence_in(BREAKDOWNS.keys) ||
                       BREAKDOWNS.keys.first
        @period = @layout.period(params)
        @assistants_by = ChartGranularity.new(
          params,
          period: @period,
          since: ChartGranularity::NEW_SOURCES_SINCE,
          param: :assistants_by
        )
        stats = GenerativeAiStat.where(search_type: @search_type.value)

        days = @period.apply(stats).pluck(:date, :impressions, :clicks)
        @daily = days.to_h { |date, impressions, _| [date, impressions] }
        @total = totals(days)
        # Only with days from before the period compared with, since a period
        # before the upload's first day would read as a jump from nothing.
        if @period.compare? &&
          stats.where(:date.lte => @period.previous.from).exists?
          previous_days = @period.previous.apply(stats).pluck(:date, :impressions, :clicks)
          @previous_daily = previous_days.to_h do |date, impressions, _|
            [date, impressions]
          end
          @previous_clicks = previous_days.to_h do |date, _, clicks|
            [date, clicks]
          end
          @previous_total = totals(previous_days)
        end
        @trend = trend(days, previous_days)
        upload = (GenerativeAiRow.latest(@search_type.value) if @search_type.value)
        @breakdowns = GenerativeAiRow.of(upload)
        @covered = upload&.range

        rows = dates? ? date_rows(stats) : breakdown_rows
        @row_filter = RowFilter.new(params, columns: row_filter_columns)
        @pagination = @layout.pagination(rows.where(@row_filter.selector), params)
        @rows = @pagination.records.to_a
        @country_impressions, @country_clicks = country_figures if @breakdown == "countries"
        @device_shares = device_shares if @breakdown == "devices"
        # Any other total would give a share that disagrees with Google
        # insights'. The upload's own type can't narrow it, being Google's label
        # ("Web (text-based)") rather than the API's.
        @organic_daily = (@period.from..@period.to).zip(Summary.new(@period).daily(:impressions)).to_h
        @top_pages = top_pages if @breakdown == "pages"
        if @covered && SEARCH_BREAKDOWNS.include?(@breakdown)
          @search_impressions = search_impressions
        end
        @assistants = Mixpanel::AiAssistants.new(@period)
      end

      def create
        file = params[:file]
        unless file.respond_to?(:path)
          redirect_to google_search_console_generative_ai_path,
                      alert: "Choose the spreadsheet Search Console's Export button made, then upload it." and return
        end

        workbook = GenerativeAiWorkbook.new(file.path)
        if (other = GenerativeAiStat.duplicate_of(workbook))
          redirect_to google_search_console_generative_ai_path,
                      alert: "This export's figures match the #{other} ones already uploaded for " \
                             "#{l(workbook.from)} – #{l(workbook.to)} day for day, though it says it's #{workbook.search_type}. Check the search type picked in Search Console, then export it again." and return
        end

        result = nil
        # Two uploads at once could each stamp some of the rows, leaving the
        # latest upload with only part of its breakdowns.
        recorded = SyncLock.hold("google/generative_ai") do
          result = GenerativeAiStat.record(workbook)
          GenerativeAiRow.record(workbook)
        end
        unless recorded
          redirect_to google_search_console_generative_ai_path,
                      alert: "Another export is still being uploaded. Try again in a moment." and return
        end

        redirect_to google_search_console_generative_ai_path(SearchType.new(workbook.search_type, GenerativeAiStat.search_types.first).query),
                    notice: "Uploaded #{workbook.search_type} figures for #{l(workbook.from)} – #{l(workbook.to)}: " \
                            "#{helpers.pluralize(result.created, "new day")}, #{helpers.pluralize(result.updated, "day")} updated. " \
                            "Pages, countries and devices now show this upload's range."
      rescue GenerativeAiWorkbook::Error => error
        redirect_to google_search_console_generative_ai_path,
                    alert: error.message
      end

      private

      def dates?
        @breakdown == "dates"
      end

      # Only the columns the table shows, so a filter never hides rows by
      # a figure that isn't on screen. A day is picked with the period
      # instead.
      def row_filter_columns
        clicks, impressions, ctr = METRICS
        shown = @layout.visible_columns.map(&:key)
        text = RowFilter::Column.new(
          field: :label,
          label: BREAKDOWNS.fetch(@breakdown).last,
          kind: :text
        ) unless dates?
        figures = [impressions, *([clicks, ctr] if @row_clicks)].select do |metric|
          shown.include?(metric.field.to_s)
        end.map do |metric|
          RowFilter::Column.new(
            field: metric.field,
            label: metric.label.delete_prefix("AI ").upcase_first,
            kind: :number,
            format: metric.format,
            expression: (CTR_EXPRESSION if metric == ctr)
          )
        end
        [text, *figures].compact
      end

      # No sync runs here, so there's no settling day to mark.
      def unsettled_from
        nil
      end

      # Started as Search performance starts, so the two pages read alike.
      # Clicks and CTR only while the period or the one compared with has
      # some, since days from an export made before Google counted them would
      # chart as no one clicking.
      def trend(days, previous_days)
        clicked = [@total, @previous_total].compact.any? do |total|
          total.value(:clicks)
        end
        available = METRICS.map(&:field).select do |field|
          clicked || field == :impressions
        end
        selection = DailyReport::TrendSelection.read(params, available: available, period: @period)
        current = trend_buckets(@period, days, selection.by)
        previous = trend_buckets(@period.previous, previous_days, selection.by).values.first(current.size) if previous_days
        DailyReport::Trend.new(
          dates: current.keys,
          selection: selection,
          values: available.index_with do |field|
            current.values.map { |row| row.value(field) }
          end,
          previous: (available.index_with do |field|
            previous.map { |row| row.value(field) }
          end if previous)
        )
      end

      # Every bucket of the period, so one no day was uploaded for is a gap
      # rather than missing from the dates.
      def trend_buckets(period, days, by)
        bucket = ChartGranularity::BUCKETS.fetch(by)
        stored = days.group_by { |date, _, _| bucket.(date.to_date) }
        (period.from..period.to).map(&bucket).uniq.index_with do |start|
          totals(stored[start] || [])
        end
      end

      # Clicks and CTR over only the days uploaded with clicks, since days
      # from an export made before Google counted them would read as no one
      # clicking and pull CTR down.
      def totals(days)
        clicked = days.reject { |_, _, clicks| clicks.nil? }
        clicks = clicked.sum(&:third) if clicked.any?
        shown = clicked.sum(&:second)
        GroupedScope::Row.new(
          "impressions" => (days.sum(&:second) if days.any?),
          "clicks" => clicks,
          "ctr" => (clicks.fdiv(shown) if clicks && shown.positive?)
        )
      end

      # Search Console's own impressions over the upload's range, by the same
      # key the table's rows are read by, so a row's AI share is of the days
      # its AI impressions were counted over.
      def search_impressions
        search = Summary.new(Period.new({
          from: @covered.begin.iso8601,
          to: @covered.end.iso8601
        }))
        rows = @breakdown == "pages" ? search.pages : search.countries
        rows.transform_values(&:impressions).select do |_, impressions|
          impressions.positive?
        end.presence
      end

      def date_rows(stats)
        @sorting = Sorting.new(
          params,
          columns: DATE_SORT_COLUMNS,
          tiebreaker: :date,
          default: @layout.default_sort
        )
        @row_total = @total.value(:impressions)
        @row_clicks = @total.value(:clicks)
        @row_clicks_shown = @period.apply(stats).where(:clicks.ne => nil).sum(:impressions) if @row_clicks
        @sorting.apply(@period.apply(stats))
      end

      # Every country rather than a page of them, and summed by code, since
      # two of Google's names can share one. Those that matched no code stay
      # in the table only. No clicks from an export without them, so it
      # doesn't read as never clicked.
      def country_figures
        rows = @breakdowns.where(breakdown: "countries", :country.ne => nil).group_by(&:country)
        impressions = rows.transform_values do |country|
          country.sum(&:impressions)
        end
        clicks = rows.transform_values do |country|
          country.sum { |row| row.clicks.to_i }
        end if rows.values.flatten.any?(&:clicks)
        [impressions, clicks]
      end

      # Every device rather than a page of them, so the donuts read the same
      # whichever page of the table is open. No clicks from an export without
      # them, so it doesn't read as never clicked.
      def device_shares
        rows = @breakdowns.where(breakdown: "devices").to_a
        clicks, impressions = METRICS.first(2)
        {
          clicks => (rows.to_h { |row| [row.label, row.clicks.to_i] } if rows.any?(&:clicks)),
          impressions => rows.to_h { |row| [row.label, row.impressions] }
        }.compact
      end

      # The busiest of every page, not of the table's page, so the chart
      # reads the same whichever page of the table is open.
      def top_pages
        @breakdowns.where(breakdown: "pages").order(impressions: :desc).limit(TOP_PAGES).to_a
      end

      # The upload's, whatever period is picked, since Google gives them no
      # days.
      def breakdown_rows
        @sorting = Sorting.new(
          params,
          columns: (@breakdown == "countries" ? COUNTRY_SORT_COLUMNS : SORT_COLUMNS),
          tiebreaker: :label,
          default: @layout.default_sort
        )
        rows = @breakdowns.where(breakdown: @breakdown)
        @row_total = rows.sum(:impressions) if @covered
        if @covered && (clicked = rows.where(:clicks.ne => nil)).exists?
          @row_clicks = clicked.sum(:clicks)
          @row_clicks_shown = clicked.sum(:impressions)
        end
        @sorting.apply(rows)
      end
    end
  end
end
