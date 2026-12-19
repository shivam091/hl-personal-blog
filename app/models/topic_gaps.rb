# encoding: UTF-8

require "csv"

class TopicGaps
  MIN_IMPRESSIONS = {
    "10" => "10+",
    "50" => "50+",
    "100" => "100+",
    "500" => "500+"
  }.freeze
  DEFAULT_MIN_IMPRESSIONS = 10
  # An entry naming under half of a query's words is about something else.
  MIN_COVERAGE = 0.5
  # Words that say how someone searches rather than what for.
  STOP_WORDS = %w[
    a an and are as at be by can do does for from how i in is it my of on or the to use using vs what when where which why
    with you your example examples tutorial guide
  ].to_set.freeze
  EXPORTS = {
    "queries" => "Search queries",
    "site-search" => "Site searches that found nothing"
  }.freeze

  Gap = Struct.new(
    :query,
    :clicks,
    :impressions,
    :position,
    :page_path,
    :closest,
    :reason,
    :by_engine,
    keyword_init: true
  ) do
    def seen_on
      by_engine.sort_by { |name, row| [-row.impressions, name] }
    end
  end
  Topic = Struct.new(:word, :gaps, keyword_init: true) do
    def impressions
      gaps.sum(&:impressions)
    end
  end

  attr_reader :period, :country, :min_impressions

  def initialize(period, country: nil, min_impressions: DEFAULT_MIN_IMPRESSIONS, engine: Google::SearchConsole::Summary.new(period, country: country))
    @period = period
    @engine = engine
    @country = country
    @min_impressions = min_impressions
  end

  def any?
    @engine.any?
  end

  # Most seen first. Searches for the blog by name are left out, since they
  # find it whatever it has written.
  def gaps
    @gaps ||= begin
      rows = @engine.queries.select do |row|
        row.impressions >= min_impressions &&
          !row[:query].to_s.match?(Google::SearchConsole::QueryGroups::BRAND)
      end
      # From every country, as per-page queries aren't split by one.
      ranking = @engine.ranking_pages(rows.map { |row| row[:query] })
      rows.filter_map do |row|
        words = words_of(row[:query])
        next if words.empty?

        closest = entries.min_by do |entry|
          [-coverage(words, entry[:words]), entry[:path].size, entry[:path]]
        end
        unless closest && coverage(words, closest[:words]) >= MIN_COVERAGE
          closest = nil
        end
        reason = reason(row[:query], words, ranking[row[:query]], closest)
        next unless reason

        Gap.new(
          query: row[:query],
          clicks: row.clicks,
          impressions: row.impressions,
          position: row.position,
          by_engine: (row.by_engine if row.respond_to?(:by_engine)),
          page_path: ranking[row[:query]],
          closest: closest&.fetch(:entry),
          reason: reason
        )
      end.sort_by { |gap| [-gap.impressions, gap.query] }
    end
  end

  # Each gap under the word it shares with the most other gaps' impressions,
  # so a topic's queries gather under its own name rather than whichever
  # word comes first; on a tie the earlier word, as a query usually opens
  # with its subject.
  def topics(limit: 20)
    weight = gaps.each_with_object(Hash.new(0)) do |gap, sums|
      words_of(gap.query).each { |word| sums[word] += gap.impressions }
    end
    grouped = gaps.group_by do |gap|
      words_of(gap.query).each_with_index.max_by do |word, index|
        [weight[word], -index]
      end.first
    end
    grouped.map { |word, of_word| Topic.new(word: word, gaps: of_word) }
      .sort_by { |topic| [-topic.impressions, topic.word] }.first(limit || grouped.size)
  end

  # Several engines at once, so each gap says which of them showed it.
  def together?
    @engine.is_a?(AllEnginesSearch)
  end

  def compared?
    @engine.compared?
  end

  def previous_queries
    @engine.previous_queries if compared?
  end

  def previous_impressions(topic)
    topic.gaps.sum { |gap| previous_queries&.dig(gap.query)&.impressions.to_i }
  end

  # Nil until site search was counted before the days compared with, so a
  # term isn't set against a stretch that couldn't have counted it.
  def previous_terms
    site_search.previous_terms if site_search.previous
  end

  def site_search
    @site_search ||= Mixpanel::SiteSearch.new(period, country: country)
  end

  def not_found_terms(limit: 20)
    site_search.not_found_terms(limit: limit)
  end

  def to_csv(export = EXPORTS.keys.first)
    CSV.generate do |csv|
      if export == "site-search"
        csv << ["Search term", "Searches finding nothing", "Searches", "Sessions"]
        earlier = previous_terms
        not_found_terms(limit: nil).each do |term|
          before = earlier&.[](term.term)
          csv << [term.term, CompareChange.cell(term.not_found, before&.not_found, compare: !earlier.nil?),
            CompareChange.cell(term.searches, before&.searches, compare: !earlier.nil?), term.sessions]
        end
      else
        csv << ["Topic", "Query", "Clicks", "Impressions", "Position", "Ranking page", "Closest entry", "Why", *("Seen on" if together?)]
        topics(limit: nil).each do |topic|
          topic.gaps.each do |gap|
            before = previous_queries&.[](gap.query)
            csv << [topic.word, gap.query, CompareChange.cell(gap.clicks, before&.clicks, compare: compared?),
              CompareChange.cell(gap.impressions, before&.impressions, compare: compared?), gap.position&.round(1), gap.page_path, gap.closest&.url, gap.reason,
              *(gap.seen_on.map { |name, row| "#{name}: #{row.impressions}" }.join("; ") if together?)]
          end
        end
      end
    end
  end

  private

  # Nil when an entry answering the query is what ranks for it.
  def reason(query, words, page_path, closest)
    ranking = page_path && entries_by_path[page_path.chomp("/").presence || "/"]
    if closest.nil?
      "No entry covers it"
    elsif page_path.nil?
      "No page of the blog ranks for it" if @engine.names_every_ranking_page?(query)
    elsif page_path.chomp("/").empty?
      "Only the home page ranks"
    elsif ranking.nil?
      "Only a listing page ranks"
    elsif coverage(words, ranking[:words]) < MIN_COVERAGE
      "Ranks with a loosely matched entry"
    end
  end

  def entries
    @entries ||= FeedEntry.includes(:tags, :categories).map do |entry|
      text = [entry.name, entry.description, *entry.tag_names, *entry.category_names].join(" ")
      {
        entry: entry,
        path: IndexCoverage.path_of(entry.url).chomp("/"),
        words: words_of(text).to_set
      }
    end
  end

  def entries_by_path
    @entries_by_path ||= entries.index_by { |entry| entry[:path] }
  end

  def coverage(words, entry_words)
    words.count { |word| entry_words.include?(word) }.fdiv(words.size)
  end

  # A trailing s dropped, so "grids" finds "grid"; not from short words or
  # ones ending "ss", where it's part of the word, as in "css" or "class".
  def words_of(text)
    text.to_s.downcase.scan(/[\p{L}\p{N}+#]+/).filter_map do |word|
      if word.size > 3 && word.end_with?("s") && !word.end_with?("ss")
        word = word.delete_suffix("s")
      end
      word unless STOP_WORDS.include?(word)
    end.uniq
  end
end
