# encoding: UTF-8

module Bing
  # Bing gives these as totals for the range picked on download and writes no
  # dates into the file, so each upload is kept apart and only the latest
  # read, rather than adding up exports whose ranges may overlap.
  class BreakdownTotal
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_breakdown_totals"

    KINDS = %w[countries devices].freeze
    # Bing's own code reads as a total, but only with it do the countries add up
    # to the devices' figures.
    OTHER_COUNTRIES = CountryCodes::UNKNOWN

    field :kind, type: String
    # So countries and devices can share a table.
    field :label, type: String
    field :clicks, type: Integer, default: 0
    field :impressions, type: Integer, default: 0
    field :position, type: Float
    field :exported_on, type: Date
    field :uploaded_at, type: Time

    index({kind: 1, uploaded_at: -1})

    validates :kind, inclusion: {in: KINDS}
    validates :label, presence: true

    # A renamed file says nothing of when it was exported.
    def day
      exported_on || uploaded_at.to_date
    end

    class << self
      def latest_upload(kind)
        where(kind: kind).order(uploaded_at: :desc).first
      end

      def of(upload)
        if upload
          where(kind: upload.kind, uploaded_at: upload.uploaded_at)
        else
          none
        end
      end

      def record(export)
        shared = {
          kind: export.kind,
          exported_on: export.exported_on&.mongoize,
          uploaded_at: Time.current
        }.compact
        collection.insert_many(export.rows.map do |row|
          {**shared, **row.compact}
        end)
        export.rows.size
      end
    end
  end
end
