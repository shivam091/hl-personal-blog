# encoding: UTF-8

require "csv"

module Bing
  # Bing's API splits nothing by country or device, but Search Performance's
  # download does. Checked before anything is kept, so a wrong file changes
  # nothing.
  class BreakdownExport
    Error = Class.new(StandardError)

    KINDS = {"Country" => "countries", "Device" => "devices"}.freeze
    FIGURES = ["Impressions", "Clicks", "Avg. Position"].freeze
    # Bing's own code, which every other section would take for a country.
    UNNAMED_COUNTRIES = "WW"
    # The file holds no date, and an older one can be uploaded late.
    FILENAME_DATE = /_(\d{1,2})_(\d{1,2})_(\d{4})\b/

    attr_reader :kind, :rows, :exported_on

    def initialize(path, filename)
      heading, *lines = read(path)
      heading = Array(heading).map { |cell| cell.to_s.strip }
      @kind = KINDS[heading.first]
      missing = FIGURES - heading
      if @kind.nil? || missing.any?
        raise Error, "This doesn't look like Bing's country or device export: it should have a Country or Device column, then " \
          "#{FIGURES.to_sentence}, but has #{heading.compact_blank.to_sentence.presence || "no columns"}."
      end

      columns = FIGURES.map { |name| heading.index(name) }
      @rows = lines.filter_map do |line|
        row_for(line, *columns) if line.first.present?
      end
      raise Error, "The #{@kind} export has no rows in it." if @rows.empty?

      @exported_on = date_in(filename)
    end

    private

    def read(path)
      CSV.read(path, encoding: "bom|utf-8")
    rescue CSV::MalformedCSVError, ArgumentError, EncodingError
      raise Error, "This file couldn't be read. Upload the .csv file Bing's Search Performance download makes."
    end

    # Bing rounds its CTR, so it's worked out from the counts instead.
    def row_for(line, impressions, clicks, position)
      label = line.first.strip
      {
        label: kind == "countries" ? country(label) : label,
        impressions: count(line[impressions], label),
        clicks: count(line[clicks], label),
        position: position(line[position], label)
      }
    end

    def country(code)
      if code.casecmp?(UNNAMED_COUNTRIES)
        BreakdownTotal::OTHER_COUNTRIES
      else
        CountryCodes.normalise(code)
      end
    end

    def count(value, label)
      Integer(value.to_s.delete(",").strip, 10).tap do |number|
        raise ArgumentError if number.negative?
      end
    rescue ArgumentError
      raise Error, "The row for #{label} has #{value.inspect} where a count should be."
    end

    # Bing writes 0 where it has no position, which would read as better than
    # any real one.
    def position(value, label)
      return if value.blank?

      Float(value.to_s.strip).then { |number| number if number.positive? }
    rescue ArgumentError
      raise Error, "The row for #{label} has #{value.inspect} where an average position should be."
    end

    def date_in(filename)
      month, day, year = filename.to_s.match(FILENAME_DATE)&.captures&.map(&:to_i)
      Date.new(year, month, day) if year && Date.valid_date?(year, month, day)
    end
  end
end
