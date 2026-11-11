# encoding: UTF-8

module Google
  module SearchConsole
    class GenerativeAiRow
      include Mongoid::Document

      # Apart from the blog's live database, so Google's copies can't crowd it
      # out of its storage (see config/mongoid.yml).
      store_in client: :google

      BREAKDOWNS = %w[pages countries devices].freeze

      Upload = Struct.new(
        :search_type,
        :from,
        :to,
        :uploaded_at,
        keyword_init: true
      ) do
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
      # Tells the latest upload's rows from earlier ones', which stay. None on
      # rows from when each upload replaced the last.
      field :uploaded_at, type: Time

      # Latest upload first, so finding it and reading its breakdowns by
      # impressions both run off it.
      index({search_type: 1, uploaded_at: -1, breakdown: 1, impressions: -1})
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

        def of(upload)
          if upload
            where(search_type: upload.search_type, from: upload.from, to: upload.to, uploaded_at: upload.uploaded_at)
          else
            none
          end
        end

        # The one sent last rather than the one reaching furthest, since the
        # ranges can overlap and Google gives no days to add them up by.
        def latest(search_type)
          row = where(search_type: search_type).order(uploaded_at: :desc).only(:from, :to, :uploaded_at).first
          Upload.new(
            search_type: search_type,
            from: row.from,
            to: row.to,
            uploaded_at: row.uploaded_at
          ) if row
        end

        # A label Google lists twice in one tab is added up into one row, as
        # the unique index allows only one.
        def record(workbook)
          now = Time.current
          rows = BREAKDOWNS.flat_map do |breakdown|
            workbook.public_send(breakdown).group_by do |label, _, _|
              label.to_s
            end.map do |label, repeats|
              clicks = repeats.filter_map(&:third)
              {
                search_type: workbook.search_type,
                from: workbook.from,
                to: workbook.to,
                breakdown: breakdown,
                label: label,
                impressions: repeats.sum(&:second),
                clicks: (clicks.sum if clicks.any?),
                country: (country_code(label) if breakdown == "countries"),
                uploaded_at: now
              }.compact
            end
          end
          return if rows.empty?

          collection.bulk_write(rows.map do |row|
            {
              replace_one: {
                filter: row.slice(:search_type, :from, :to, :breakdown, :label),
                replacement: row,
                upsert: true
              }
            }
          end)
        end
      end
    end
  end
end
