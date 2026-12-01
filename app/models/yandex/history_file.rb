# encoding: UTF-8

require "csv"

module Yandex
  class HistoryFile
    Error = Class.new(StandardError)

    COLUMNS = %w[date path query regionId clicks impressions position].freeze

    attr_reader :rows

    def initialize(zipped)
      table = CSV.parse(ActiveSupport::Gzip.decompress(zipped).force_encoding(Encoding::UTF_8), headers: true)
      # With nothing to give, Yandex sends an empty file, without a header.
      missing = table.headers.empty? ? [] : COLUMNS - table.headers
      raise Error, "Yandex's export has no column for #{missing.to_sentence}" if missing.any?

      @rows = table.filter_map { |line| row(line) }
    rescue Zlib::Error, CSV::MalformedCSVError => e
      raise Error, "Yandex's export couldn't be read: #{e.message}"
    end

    private

    def row(line)
      date = ApiClient.parse_date(line["date"])
      if date.nil? || line["path"].blank? || !line["impressions"].to_i.positive?
        return
      end

      page = "#{Blog.url}#{line["path"]}"
      # The region by its id, since its name comes in Russian.
      {
        date: date,
        page: page,
        page_path: IndexCoverage.path_of(page),
        query: line["query"].presence,
        region: line["regionId"].presence,
        clicks: line["clicks"].to_i,
        impressions: line["impressions"].to_i,
        position: (line["position"].to_f if line["position"].to_f.positive?)
      }
    end
  end
end
