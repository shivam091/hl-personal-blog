# encoding: UTF-8

module Mixpanel
  # What readers typed into the blog's own search, by term rather than by
  # single search, since one reader retyping a term is still one thing they
  # looked for.
  class SiteSearch
    EVENTS = %w[view_search_results search_no_results].freeze

    attr_reader :period, :country

    def initialize(period, country: nil)
      @period = period
      @country = country
    end

    def any?
      Event.human.named(EVENTS).exists?
    end

    # Nil without a comparison, or before any search was stored, so a period
    # that began tracking isn't set against nothing as if it were a collapse.
    def previous
      return @previous if defined?(@previous)

      stored = period.compare_countries? || Event.human.named(EVENTS).where(:date.lte => period.previous.from).exists?
      @previous = (SiteSearch.new(period.previous, country: country) if period.compare? && stored)
    end

    def previous_terms
      @previous_terms ||= previous&.terms&.index_by(&:term) || {}
    end

    # Each with the sessions it came up in and the results it found on
    # average, which Report counts as it counts the search page's.
    def terms
      @terms ||= Insights::CountryReport.new(period, period.country || country).search_terms
    end

    def searches
      terms.sum(&:searches)
    end

    def not_found_share
      searches.positive? ? terms.sum(&:not_found).fdiv(searches) : nil
    end

    def top_terms(limit: 20)
      terms.sort_by { |row| [-row.searches, row.term] }.first(limit || terms.size)
    end

    def not_found_terms(limit: 20)
      rows = terms.select { |row| row.not_found.positive? }
      rows.sort_by { |row| [-row.not_found, row.term] }.first(limit || rows.size)
    end

    def to_csv
      CSV.generate do |csv|
        csv << ["Search term", "Searches", "Sessions", "Found nothing", "Share found nothing", "Mean results"]
        top_terms(limit: nil).each do |row|
          before = previous_terms[row.term]
          csv << [row.term, CompareChange.cell(row.searches, before&.searches.to_i, compare: !previous.nil?), row.sessions,
            CompareChange.cell(row.not_found, before&.not_found.to_i, compare: !previous.nil?), row.not_found_share&.round(4), row.results&.round(1)]
        end
      end
    end
  end
end
