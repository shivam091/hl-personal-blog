# encoding: UTF-8

module Google
  module SearchConsole
    # Read the way the blog's own figures are, so the two can sit side by
    # side. Every search type together, so a reader found through image or
    # video search counts as much as one found through web search.
    class Summary
      attr_reader :period, :country

      def initialize(period, country: nil)
        @period = period
        @country = country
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

      def previous_synced?
        return @previous_synced if defined?(@previous_synced)

        @previous_synced = period.compare_countries? ||
                             Stat.where(:date.lte => period.previous.from).exists?
      end

      def pages(within = period)
        @pages ||= {}
        @pages[within.key] ||= Stat.grouped(within.apply(Stat.page_totals), by: [:page_path])
                                 .index_by { |row| row[:page_path] }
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

      def countries(within = period)
        criteria = CountryStat.site_wide
        if country.is_a?(CountryCodes::Except)
          criteria = criteria.where(country: CountryCodes.criterion(country))
        end
        rows = CountryStat.grouped(within.apply(criteria), by: [:country])
        rows.index_by { |row| row[:country] }
      end

      def days_with_data(within = period)
        within.apply(Stat.site_totals).distinct(:date).map(&:to_date)
      end

      private

      def totals_criteria(within)
        code = within.country || country
        criteria = if code
          CountryStat.site_wide.where(country: CountryCodes.criterion(code))
        else
          Stat.site_totals
        end
        within.apply(criteria)
      end
    end
  end
end
