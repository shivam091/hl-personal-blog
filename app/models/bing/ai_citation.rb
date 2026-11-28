# encoding: UTF-8

require "csv"

module Bing
  # A cited page or a grounding query from the latest export. Bing gives
  # these as totals for the range picked on export and writes no dates into
  # the file, so only the latest upload is kept, whole, rather than adding
  # exports whose ranges may overlap.
  class AiCitation
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_ai_citations"

    KINDS = %w[pages queries].freeze

    field :kind, type: String
    # One field for a page's URL or a query's words, so both uploads share a
    # table and an export.
    field :label, type: String
    field :page_path, type: String
    field :citations, type: Integer, default: 0
    field :intent, type: String
    field :topic, type: String
    # Of every site's citations for the query, as a fraction. Bing works it
    # out query by query, so it isn't added up or averaged.
    field :citation_share, type: Float
    field :uploaded_at, type: Time

    index({kind: 1, uploaded_at: -1, citations: -1})

    validates :kind, inclusion: {in: KINDS}
    validates :label, presence: true

    class << self
      def latest_upload(kind)
        where(kind: kind).max(:uploaded_at)
      end

      # By the upload's time too, so rows left from before uploads replaced
      # each other aren't mixed in.
      def latest(kind)
        uploaded_at = latest_upload(kind)
        uploaded_at ? where(kind: kind, uploaded_at: uploaded_at) : none
      end

      def replace(kind, rows)
        now = Time.current
        where(kind: kind).delete_all
        documents = rows.map do |row|
          {kind: kind, label: row[:label], citations: row[:citations], intent: row[:intent], topic: row[:topic],
           citation_share: row[:citation_share], page_path: (path_of(row[:label]) if kind == "pages"), uploaded_at: now}.compact
        end
        collection.insert_many(documents) if documents.any?
        documents.size
      end

      def to_csv(citations, kind)
        CSV.generate do |csv|
          csv << [kind == "pages" ? "Page" : "Grounding query", "Citations", *(["Intent", "Topic", "Citation share"] if kind == "queries")]
          citations.each do |citation|
            csv << [citation.label, citation.citations, *([citation.intent, citation.topic, citation.citation_share] if kind == "queries")]
          end
        end
      end

      private

      def path_of(url)
        URI.parse(url).path.presence || "/"
      rescue URI::InvalidURIError
        nil
      end
    end
  end
end
