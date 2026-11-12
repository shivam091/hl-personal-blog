# encoding: UTF-8

module Google
  module SearchConsole
    class GenerativeAiRow
      include Mongoid::Document

      # Apart from the blog's live database, so Google's copies can't crowd it
      # out of its storage (see config/mongoid.yml).
      store_in client: :google

      BREAKDOWNS = %w[pages countries devices].freeze

      Upload = Struct.new(:search_type, :from, :to, keyword_init: true) do
        def range
          from..to
        end
      end

      field :search_type, type: String
      # Google totals the breakdowns over the export's whole range and gives
      # no days, so the range is all that dates them.
      field :from, type: Date
      field :to, type: Date
      field :breakdown, type: String
      field :label, type: String
      # A country's alpha-2 code, as every other stat codes countries, so it
      # reads as they do; none for a name Google spells some new way.
      field :country, type: String
      field :impressions, type: Integer, default: 0
      # None from an export made before Google counted clicks, so the row
      # isn't read as never clicked.
      field :clicks, type: Integer

      # Latest range first, so finding the latest upload and reading one upload's breakdown by impressions
      # both run off it.
      index({search_type: 1, to: -1, from: 1, breakdown: 1, impressions: -1})
      # One row per label in an upload's breakdown, so an upload sent twice at
      # once can't keep its rows twice.
      index({search_type: 1, from: 1, to: 1, breakdown: 1, label: 1}, {unique: true})

      validates :search_type, :from, :to, presence: true
      validates :breakdown, inclusion: {in: BREAKDOWNS}
      validates :label, presence: true

      class << self
        def country_code(name)
          CountryCodes.from_name(name)
        end

        # By path, as every other page figure is kept, so the two line up.
        def page_path(url)
          URI.parse(url).path.presence || "/"
        rescue URI::InvalidURIError
          nil
        end

        def of(upload)
          upload ? where(search_type: upload.search_type, from: upload.from, to: upload.to) : none
        end

        def latest(search_type)
          row = where(search_type: search_type).only(:from, :to).first
          Upload.new(search_type: search_type, from: row.from, to: row.to) if row
        end

        # A label Google lists twice in one tab is added up into one row, as
        # the unique index allows only one.
        def replace(workbook)
          rows = BREAKDOWNS.flat_map do |breakdown|
            workbook.public_send(breakdown).group_by { |label, _, _| label.to_s }.map do |label, repeats|
              clicks = repeats.filter_map(&:third)
              {search_type: workbook.search_type, from: workbook.from, to: workbook.to, breakdown: breakdown, label: label,
               impressions: repeats.sum(&:second), clicks: (clicks.sum if clicks.any?),
               country: (country_code(label) if breakdown == "countries")}.compact
            end
          end
          # Every earlier upload of the type goes, whatever days it covered, so
          # the last processed export is always the one read.
          where(search_type: workbook.search_type).delete_all
          collection.insert_many(rows) if rows.any?
        end
      end
    end
  end
end
