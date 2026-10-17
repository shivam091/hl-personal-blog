# encoding: UTF-8

module Google
  module SearchConsole
    class GenerativeAiRow
      include Mongoid::Document

      BREAKDOWNS = %w[pages countries devices].freeze
      # The latest, last month's and the month before's: enough for a comparison a month or more apart even
      # right after a month's first upload, since the month before last ends 28 days or more before it.
      KEEP_UPLOADS = 3

      # One export's breakdowns. The range is what tells uploads apart, since a re-export of the same days
      # replaces the one before.
      Upload = Struct.new(:search_type, :from, :to, :rows, :uploaded_at, keyword_init: true) do
        def range
          from..to
        end

        def days
          (to - from).to_i + 1
        end

        def month
          to.beginning_of_month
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

      # Latest range first, so finding the latest upload and reading one upload's breakdown by impressions
      # both run off it.
      index({search_type: 1, to: -1, from: 1, breakdown: 1, impressions: -1})

      validates :search_type, :from, :to, presence: true
      validates :breakdown, inclusion: {in: BREAKDOWNS}
      validates :label, presence: true

      def self.country_code(name)
        CountryCodes.from_name(name)
      end

      # By path, as every other page figure is kept, so the two line up.
      def self.page_path(url)
        URI.parse(url).path.presence || "/"
      rescue URI::InvalidURIError
        nil
      end

      # Totals over different ranges can't be added together, so every reader takes one upload's rows,
      # never the search type's.
      def self.of(upload)
        upload ? where(search_type: upload.search_type, from: upload.from, to: upload.to) : none
      end

      # The one reaching furthest, rather than the one uploaded last, so an older export uploaded to fill
      # in history doesn't take over every report.
      def self.latest(search_type)
        row = where(search_type: search_type).order(to: :desc, _id: :desc).only(:from, :to).first
        Upload.new(search_type: search_type, from: row.from, to: row.to) if row
      end

      # Newest first, by the same order as latest.
      def self.uploads(search_type)
        collection.aggregate([
          {"$match" => {"search_type" => search_type}},
          {"$group" => {"_id" => {"from" => "$from", "to" => "$to"}, "rows" => {"$sum" => 1}, "last" => {"$max" => "$_id"}}}
        ]).map do |group|
          Upload.new(search_type: search_type, from: group["_id"]["from"].to_date, to: group["_id"]["to"].to_date,
            rows: group["rows"], uploaded_at: group["last"].generation_time.in_time_zone)
        end.sort_by { |upload| [upload.to, upload.uploaded_at] }.reverse
      end

      def self.replace(workbook)
        rows = BREAKDOWNS.flat_map do |breakdown|
          workbook.public_send(breakdown).map do |label, impressions|
            {search_type: workbook.search_type, from: workbook.from, to: workbook.to, breakdown: breakdown, label: label.to_s,
             impressions: impressions, country: (country_code(label) if breakdown == "countries")}.compact
          end
        end
        where(search_type: workbook.search_type, from: workbook.from, to: workbook.to).delete_all
        collection.insert_many(rows) if rows.any?
        prune(workbook.search_type)
      end

      # Uploads days apart cover nearly the same days, so the newest of each month is kept rather than the
      # newest few, and comparisons can reach a month back.
      def self.prune(search_type)
        uploads = uploads(search_type)
        kept = uploads.each_with_object([]) do |upload, months|
          break months if months.size >= KEEP_UPLOADS

          months << upload if months.none? { |other| other.month == upload.month }
        end
        (uploads - kept).each { |upload| of(upload).delete_all }
      end
    end
  end
end
