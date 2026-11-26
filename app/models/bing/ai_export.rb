# encoding: UTF-8

require "csv"

module Bing
  # Bing's AI Performance report has no API, only downloads: one a day,
  # one a cited page and one a grounding query, each as CSV or Excel.
  # Microsoft publishes none of their column names, so the header row is
  # found by what its columns are about rather than by exact names, and the
  # file is read whole and checked before anything is kept.
  class AiExport
    Error = Class.new(StandardError)

    KINDS = {
      "days" => "daily",
      "pages" => "pages",
      "queries" => "grounding queries"
    }.freeze
    # A title or the date range can sit above the header.
    HEADER_SEARCH_ROWS = 10
    COLUMNS = {
      date: ->(name) { name.match?(/\A(date|day)\b/) },
      citations: ->(name) {
        name.include?("citation") && !name.include?("share")
      },
      cited_pages: ->(name) {
        name.match?(/\bcited pages?\b/) && !name.include?("url")
      },
      url: ->(name) {
        name.include?("url") || name.match?(/\A(top |cited )?pages?\z/)
      },
      query: ->(name) { name.include?("quer") },
      intent: ->(name) { name.include?("intent") },
      topic: ->(name) { name.include?("topic") },
      citation_share: ->(name) { name.include?("share") }
    }.freeze

    attr_reader :kind, :rows

    def initialize(path, filename)
      table = read(path, filename)
      header_index = table.first(HEADER_SEARCH_ROWS).index do |row|
        columns(row)[:citations]
      end
      unless header_index
        raise Error, "This doesn't look like an AI Performance export: no column counts citations. " \
          "Upload the CSV or Excel file from Bing Webmaster Tools › AI Performance › Export."
      end

      columns = columns(table[header_index])
      @kind = kind_for(columns, table[header_index])
      @rows = table.drop(header_index + 1).filter_map do |row|
        row_for(row, columns)
      end
      raise Error, "The #{KINDS.fetch(@kind)} export has no rows in it." if @rows.empty?
    end

    def daily?
      kind == "days"
    end

    def from
      rows.map { |row| row[:date] }.min if daily?
    end

    def to
      rows.map { |row| row[:date] }.max if daily?
    end

    private

    def read(path, filename)
      if File.extname(filename.to_s).casecmp?(".csv")
        CSV.read(path, encoding: "bom|utf-8")
      else
        book = Roo::Excelx.new(path.to_s, file_warning: :ignore)
        book.sheet(book.sheets.first).to_a
      end
    rescue CSV::MalformedCSVError, Roo::Error, Zip::Error, ArgumentError, Nokogiri::XML::SyntaxError
      raise Error, "This file couldn't be read. Upload the .csv or .xlsx file AI Performance's Export makes."
    end

    def columns(row)
      names = row.map do |cell|
        cell.to_s.downcase.gsub(/[^a-z0-9%]+/, " ").strip
      end
      COLUMNS.to_h do |key, test|
        [key, names.index { |name| name.present? && test.(name) }]
      end.compact
    end

    # Microsoft publishes no column names, so which export a file is has to be
    # told from what its columns hold.
    def kind_for(columns, header)
      return "days" if columns[:date]
      return "queries" if columns[:query]
      return "pages" if columns[:url]

      raise Error, "Couldn't tell which AI Performance export this is from its columns (#{header.compact.join(", ")}). " \
        "Upload the daily, pages or grounding queries export."
    end

    def row_for(row, columns)
      citations = number(row[columns[:citations]])
      return if citations.nil?

      case kind
      when "days"
        date = date(row[columns[:date]])
        {
          date: date,
          citations: citations,
          cited_pages: (number(row[columns[:cited_pages]]) if columns[:cited_pages])
        } if date
      when "pages"
        url = row[columns[:url]].to_s.strip.presence
        {label: url, citations: citations} if url
      when "queries"
        query = row[columns[:query]].to_s.strip.presence
        return unless query

        {
          label: query,
          citations: citations,
          intent: text(row, columns[:intent]),
          topic: text(row, columns[:topic]),
          citation_share: (share(row[columns[:citation_share]]) if columns[:citation_share])
        }
      end
    end

    def text(row, index)
      row[index].to_s.strip.presence if index
    end

    def number(value)
      return value.to_i if value.is_a?(Numeric)

      cleaned = value.to_s.delete(",").strip
      cleaned.to_i if cleaned.match?(/\A\d+(\.0+)?\z/)
    end

    # Microsoft documents neither "12.5%" nor 0.125, so either is read, and
    # kept as a fraction so shares compare.
    def share(value)
      return if value.blank?
      return value.to_f / (value.to_f > 1 ? 100 : 1) if value.is_a?(Numeric)

      cleaned = value.to_s.delete(",").strip
      return unless cleaned.match?(/\A\d+(\.\d+)?%?\z/)

      if cleaned.end_with?("%") || cleaned.to_f > 1
        cleaned.to_f / 100
      else
        cleaned.to_f
      end
    end

    def date(value)
      if value.respond_to?(:to_date) && !value.is_a?(String)
        return value.to_date
      end

      text = value.to_s.strip
      return if text.empty?

      Date.iso8601(text)
    rescue Date::Error
      ["%m/%d/%Y", "%d/%m/%Y", "%b %d, %Y", "%d %b %Y"].each do |format|
        return Date.strptime(text, format)
      rescue Date::Error
        next
      end
      nil
    end
  end
end
