# encoding: UTF-8

require "csv"

module Bing
  # A cited page or a grounding query, over the span its export covered.
  # Bing gives these as totals for the range picked, not a day at a time, so
  # each upload is kept whole under that range, and replaces an earlier one
  # of the same range.
  class AiCitation
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_ai_citations"

    KINDS = %w[pages queries].freeze

    field :kind, type: String
    field :from, type: Date
    field :to, type: Date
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

    index({kind: 1, from: -1, to: -1, citations: -1})

    validates :kind, inclusion: {in: KINDS}
    validates :from, :to, :label, presence: true

    Span = Struct.new(:from, :to) do
      def key
        "#{from.iso8601}..#{to.iso8601}"
      end
    end

    class << self
      # Newest first, so the latest upload opens by default.
      def ranges(kind)
        where(kind: kind).distinct(:from).flat_map do |from|
          where(kind: kind, from: from).distinct(:to).map { |to| Span.new(from.to_date, to.to_date) }
        end.sort_by { |range| [range.to, range.from] }.reverse
      end

      def replace(kind, from, to, rows)
        now = Time.current
        where(kind: kind, from: from, to: to).delete_all
        documents = rows.map do |row|
          {kind: kind, from: from, to: to, label: row[:label], citations: row[:citations], intent: row[:intent], topic: row[:topic],
           citation_share: row[:citation_share], page_path: (path_of(row[:label]) if kind == "pages"), uploaded_at: now}.compact
        end
        collection.insert_many(documents) if documents.any?
        documents.size
      end

      def to_csv(citations, kind)
        CSV.generate do |csv|
          csv << [kind == "pages" ? "Page" : "Grounding query", "Citations", *(["Intent", "Topic", "Citation share"] if kind == "queries"), "From", "To"]
          citations.each do |citation|
            csv << [citation.label, citation.citations, *([citation.intent, citation.topic, citation.citation_share] if kind == "queries"),
              citation.from.iso8601, citation.to.iso8601]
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
