# encoding: UTF-8

module Google
  module SearchConsole
    # Read the way the blog's own figures are, so the two can sit side by
    # side. Every search type together, so a reader found through image or
    # video search counts as much as one found through web search.
    class Summary
      include SearchSummary

      NAME = "Google"

      # A page with less of a query's impressions than this is a stray
      # result, not one competing for it.
      COMPETING_SHARE = 0.1
      EXPORTS = {
        "queries" => "Queries",
        "opportunities" => "Opportunities",
        "new" => "New queries",
        "lost" => "Lost queries",
        "pages" => "Low-CTR pages",
        "ctr" => "CTR by position",
        "competing" => "Pages competing for a query",
        "countries" => "Countries"
      }.freeze

      Competition = Struct.new(
        :query,
        :clicks,
        :impressions,
        :pages,
        keyword_init: true
      )

      attr_reader :period, :country

      def initialize(period, country: nil)
        @period = period
        @country = country
      end

      def any?
        Stat.exists?
      end

      # A country's figures come from the country breakdown, which Search
      # Console counts the same way as the site's totals.
      def totals(within = period)
        @totals ||= {}
        @totals[within.key] ||= Stat.grouped(totals_criteria(within), by: []).totals
      end

      # Nil on days not synced, so a gap in the import isn't drawn as no clicks.
      # Google gives a country no row for a day it had nothing on, so the
      # site's own rows say which days were synced.
      def daily(field, within = period)
        @daily_rows ||= {}
        rows = @daily_rows[within.key] ||= begin
          grouped = Stat.grouped(totals_criteria(within), by: [:date])
          days_with_data(within).index_with { grouped.zero }.merge(grouped.index_by(&:date))
        end
        (within.from..within.to).map { |date| rows[date]&.value(field) }
      end

      # So a country's queries can be judged against another's, as its totals are.
      def queries(within = period)
        @queries ||= {}
        @queries[within.key] ||= begin
          code = within.country || country
          criteria = if code
            QueryCountryStat.site_wide.where(country: code)
          else
            QueryCountryStat.site_wide
          end
          Stat.grouped(within.apply(criteria), by: [:query]).to_a
        end
      end

      def previous_synced?
        return @previous_synced if defined?(@previous_synced)

        @previous_synced = period.compare_countries? ||
                             Stat.where(:date.lte => period.previous.from).exists?
      end

      # Queries more than one page takes a real share of, most seen first,
      # since that's where a merge or a clearer focus gains the most.
      def competing_queries(limit: 10)
        rows = Stat.grouped(period.apply(Stat.by_query.per_page), by: [:query, :page_path]).to_a
        competing = rows.group_by { |row| row[:query] }.filter_map do |query, pages|
          impressions = pages.sum(&:impressions)
          next if impressions < MIN_IMPRESSIONS

          shown = pages.select do |row|
            row.impressions >= impressions * COMPETING_SHARE
          end
          next if shown.size < 2

          Competition.new(
            query: query,
            clicks: pages.sum(&:clicks),
            impressions: impressions,
            pages: shown.sort_by do |row|
              [-row.impressions, row[:page_path].to_s]
            end
          )
        end
        competing.sort_by { |row| [-row.impressions, row.query.to_s] }.first(limit || competing.size)
      end

      def pages(within = period)
        @pages ||= {}
        @pages[within.key] ||= Stat.grouped(within.apply(Stat.page_totals), by: [:page_path])
                                 .index_by { |row| row[:page_path] }
      end

      def query_page_rows(queries)
        Stat.grouped(period.apply(Stat.by_query.per_page.where(:query.in => queries)), by: [:query, :page_path]).to_a
      end

      def page_queries(page_path, within = period, limit: 10)
        criteria = within.apply(Stat.by_query.per_page.where(page_path: page_path))
        Stat.grouped(criteria, by: [:query]).order(clicks: :desc, impressions: :desc).limit(limit).to_a
      end

      def page_totals(page_path, within = period)
        Stat.grouped(within.apply(Stat.page_totals.where(page_path: page_path)), by: []).totals
      end

      # Nil on days not synced, as the site's are; a synced day the page
      # wasn't shown is a real zero, and a position nobody saw is no position.
      def page_daily(page_path, within = period)
        rows = Stat.grouped(within.apply(Stat.page_totals.where(page_path: page_path)), by: [:date])
          .index_by(&:date)
        synced = days_with_data(within).to_set
        fields = %i[clicks impressions position]
        (within.from..within.to).each_with_object(fields.to_h do |field|
          [field, []]
        end) do |date, series|
          row = rows[date]
          fields.each do |field|
            series[field] << if row then row.value(field)
            elsif synced.include?(date) && field != :position then 0
            end
          end
        end
      end

      # Nil on days not synced, as the site's are.
      def appearances_daily(within = period, limit: 4)
        rows = AppearanceStat.grouped(within.apply(AppearanceStat.site_wide), by: [:date, :appearance]).to_a
        totals = rows.each_with_object(Hash.new(0)) do |row, sums|
          sums[row[:appearance]] += row.clicks
        end
        top = totals.select { |_, clicks| clicks.positive? }.sort_by do |appearance, clicks|
          [-clicks, appearance]
        end.first(limit).map(&:first)
        synced = days_with_data(within).to_set
        series = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        rows.each do |row|
          series[top.include?(row[:appearance]) ? row[:appearance] : :other][row.date] += row.clicks
        end
        keys = [*top]
        if series.key?(:other) && series[:other].values.sum.positive?
          keys << :other
        end
        keys.compact.to_h do |key|
          [
            key,
            (within.from..within.to).map do |date|
              series[key][date] if synced.include?(date)
            end
          ]
        end
      end

      def countries(within = period)
        criteria = within.apply(CountryStat.site_wide)
        CountryStat.grouped(criteria, by: [:country]).index_by do |row|
          row[:country]
        end
      end

      def pages_by_country(within = period)
        CountryStat.grouped(within.apply(CountryStat.per_page), by: [:page_path, :country])
          .index_by { |row| [row[:page_path], row[:country]] }
      end

      def devices(within = period)
        criteria = within.apply(DeviceStat.site_wide)
        DeviceStat.grouped(criteria, by: [:device]).index_by do |row|
          row[:device].to_s.capitalize
        end
      end

      # Every search type but web, which is most of the totals already; rows
      # stored before search types existed have none, and read as web.
      def search_types(within = period)
        rows = Stat.grouped(totals_criteria(within), by: [:search_type]).to_a.group_by do |row|
          row[:search_type] || "web"
        end
        (Performance::SEARCH_TYPES - ["web"]).filter_map do |type|
          impressions = rows.fetch(type, []).sum(&:impressions)
          [type, rows[type].sum(&:clicks), impressions] if impressions.positive?
        end
      end

      def days_with_data(within = period)
        within.apply(Stat.site_totals).distinct(:date).map(&:to_date)
      end

      def to_csv(export, blog_stats:)
        CSV.generate do |csv|
          next if write_csv(csv, export)

          case export
          when "competing"
            csv << ["Query", "Page", "Clicks", "Impressions", "Share of query's impressions", "Position"]
            competing_queries(limit: nil).each do |row|
              row.pages.each do |page|
                csv << [
                  row.query,
                  page[:page_path],
                  page.clicks,
                  page.impressions,
                  (page.impressions.to_f / row.impressions).round(4),
                  page.position&.round(1)
                ]
              end
            end
          when "countries"
            csv << ["Country", "Clicks", "Impressions", "CTR", "Position", "Blog views"]
            views = blog_stats.by_country(:views)
            countries.values.sort_by { |row| -row.clicks }.each do |row|
              csv << [
                row[:country],
                row.clicks,
                row.impressions,
                row.ctr.round(4),
                row.position&.round(1),
                views.fetch(row[:country], 0)
              ]
            end
          end
        end
      end

      private

      def totals_criteria(within)
        code = within.country || country
        criteria = if code
          CountryStat.site_wide.where(country: code)
        else
          Stat.site_totals
        end
        within.apply(criteria)
      end
    end
  end
end
