# encoding: UTF-8

module Google
  module SearchConsole
    # Search Console's Generative AI report has no API, only an Export
    # button, so its figures come in as the spreadsheet that button makes.
    # Read whole and checked before anything is kept, so a wrong file changes
    # nothing.
    class GenerativeAiWorkbook
      Error = Class.new(StandardError)

      # No Clicks column is required, so an export from before Google counted
      # clicks can still be uploaded.
      TABS = {
        "Chart" => "Date",
        "Pages" => "Top pages",
        "Countries" => "Country",
        "Devices" => "Device"
      }.freeze
      # Filters a whole report is exported under. Any other, such as one page
      # or country picked in Search Console, would make a part read as the
      # whole.
      WHOLE_REPORT_FILTERS = ["Search type", "Date"].freeze

      # Clicks are none from an export without them, rather than zero, so
      # they don't read as never clicked.
      attr_reader :daily, :pages, :countries, :devices, :search_type

      def initialize(path)
        book = Roo::Excelx.new(path.to_s, file_warning: :ignore)
        missing = TABS.keys - book.sheets
        raise Error, "This isn't a Generative AI performance export: it has no #{missing.to_sentence} #{"tab".pluralize(missing.size)}." if missing.any?

        filters = filters(book)
        others = filters.keys - WHOLE_REPORT_FILTERS
        if others.any?
          raise Error, "This export is filtered by #{others.to_sentence}. Export the report with only a date range and search type, so its figures are the whole site's."
        end

        # Required since Google split Web into text-based and multimodal, as
        # an export naming neither could be either, and kept under a guessed
        # type its figures could stand twice.
        @search_type = filters["Search type"].presence
        raise Error, "This export doesn't say which search type it's for. Export it again from Search Console, which names it on the Filters tab." unless @search_type
        rows = TABS.to_h do |tab, first|
          [tab, rows(book.sheet(tab), tab, first)]
        end
        @daily = rows["Chart"].to_h do |date, impressions, clicks|
          [date(date), [impressions, clicks]]
        end
        raise Error, "The Chart tab has no days in it." if @daily.empty?

        @pages, @countries, @devices = rows.values_at("Pages", "Countries", "Devices")
      rescue Roo::Error, Zip::Error, ArgumentError, Nokogiri::XML::SyntaxError
        raise Error, "This file couldn't be read as a spreadsheet. Upload the .xlsx file Search Console's Export button makes."
      end

      def from
        daily.keys.min
      end

      def to
        daily.keys.max
      end

      private

      # By heading rather than position, since Google put Clicks before
      # Impressions once it began counting them. Its CTR column is left out
      # for clicks ÷ impressions, which it rounds.
      def rows(sheet, tab, first)
        heading = Array(sheet.row(1)).map { |cell| cell.to_s.strip }
        impressions = heading.index("Impressions")
        unless heading.first == first && impressions
          raise Error, "The #{tab} tab should start with a #{first} column and have an Impressions one, but has #{heading.compact_blank.join(" and ").presence || "none"}."
        end

        clicks = heading.index("Clicks")
        (2..sheet.last_row.to_i).filter_map do |index|
          row = Array(sheet.row(index))
          label = row.first
          next if label.blank?

          [label.is_a?(String) ? label.strip : label, count(row[impressions], tab, index, "impressions"),
            (count(row[clicks], tab, index, "clicks") if clicks)]
        end
      end

      # Google writes "~" or "-" where it withholds a small figure, and says
      # they mean zero.
      def count(value, tab, index, name)
        return 0 if value.blank? || value.to_s.strip.in?(%w[~ -])
        if value.is_a?(Numeric) && value == value.to_i && value >= 0
          return value.to_i
        end

        Integer(value.to_s.strip.delete(","), 10).tap do |number|
          raise ArgumentError if number.negative?
        end
      rescue ArgumentError
        raise Error, "Row #{index} of the #{tab} tab has #{value.inspect} for #{name}, which isn't a count."
      end

      # Written as text by Google, though a sheet saved again in a
      # spreadsheet app may hold real dates.
      def date(value)
        value.is_a?(Date) ? value.to_date : Date.iso8601(value.to_s)
      rescue Date::Error
        raise Error, "The Chart tab has #{value.inspect} for a date, which isn't one."
      end

      def filters(book)
        return {} unless book.sheets.include?("Filters")

        sheet = book.sheet("Filters")
        (2..sheet.last_row.to_i).to_h do |index|
          sheet.row(index).first(2).map { |cell| cell.to_s.strip }
        end.except("")
      end
    end
  end
end
