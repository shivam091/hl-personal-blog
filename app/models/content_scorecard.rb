# encoding: UTF-8

# Every entry ranked on each measure there is of it, so one strong on all
# of them stands out from one that merely has the most views, and one
# shown often in search but that underperforms stands out as worth the work.
class ContentScorecard
  Measure = Struct.new(:key, :label, :format, keyword_init: true)

  MEASURES = [
    Measure.new(key: :views, label: "Views", format: :count),
    Measure.new(key: :like_rate, label: "Likes per view", format: :rate),
    Measure.new(key: :clicks, label: "Search clicks", format: :count),
    Measure.new(key: :ctr, label: "Search CTR", format: :rate),
    Measure.new(key: :performance, label: "Speed", format: :score)
  ].freeze
  SORTS = {"score" => "Best overall", "potential" => "Most potential"}.freeze
  UNKNOWN_RANK = 0.5

  Row = Struct.new(
    :item,
    :values,
    :ranks,
    :score,
    :potential,
    keyword_init: true
  )

  # AI figures are shown beside the measures but never ranked, since
  # they're totals over each engine's latest upload's range, not the period's.
  def initialize(content, ai_pages: AiPageFigures.new)
    @content = content
    @ai_pages = ai_pages
  end

  # Left out of the ranking, as clicks and CTR already say how an entry does
  # with them. None where an engine wasn't synced, as the measures have none.
  def impressions(row)
    row.item.search_impressions if @content.searches_covered?
  end

  # Ranked among the entries of the period before, so a score is set against
  # what it was then rather than against today's field.
  def previous
    return @previous if defined?(@previous)

    earlier = @content.previous
    @previous = (self.class.new(earlier) if earlier)
  end

  def previous_row(row)
    previous&.ranked_by_path&.[](row.item.path)
  end

  def rows(sort: "score")
    key = SORTS.key?(sort) ? sort.to_sym : :score
    ranked.sort_by { |row| [-row.public_send(key).to_f, row.item.path] }
  end

  def to_csv(sort: "score")
    CSV.generate do |csv|
      csv << [
        "URL",
        "Title",
        "Type",
        "Published",
        "Score",
        "Potential",
        *MEASURES.flat_map do |measure|
          [measure.label, "#{measure.label} rank"]
        end,
        "Search impressions",
        *@ai_pages.csv_headings
      ]
      rows(sort: sort).each do |row|
        entry = row.item.entry
        before = previous_row(row)
        compared = !previous.nil?
        # Speed is a snapshot, so it has no earlier figure to be set against.
        csv << [
          entry.url,
          entry.name,
          entry.type,
          entry.published_at&.utc&.iso8601,
          CompareChange.cell(row.score&.round(4), before&.score&.round(4), compare: compared),
          CompareChange.cell(row.potential&.round(4), before&.potential&.round(4), compare: compared),
          *MEASURES.flat_map do |measure|
            [
              CompareChange.cell(
                row.values[measure.key]&.round(4),
                before&.values&.[](measure.key)&.round(4),
                compare: compared && measure.key != :performance
              ),
              row.ranks[measure.key]&.round(4)
            ]
          end,
          CompareChange.cell(
            impressions(row),
            (previous.impressions(before) if before),
            compare: compared
          ),
          *@ai_pages.totals(row.item.path)
        ]
      end
    end
  end

  protected

  # Protected rather than private, since another period's scorecard looks its
  # rows up in it.
  def ranked_by_path
    @ranked_by_path ||= ranked.index_by { |row| row.item.path }
  end

  private

  # Percentile ranks within each measure, among entries that have it, so
  # views in the thousands and a CTR in hundredths weigh the same. A measure
  # an entry lacks counts as middling, so one strong on two measures can't
  # outrank one strong on five, nor be sunk by what isn't known.
  def ranked
    @ranked ||= begin
      values = @content.items.to_h { |item| [item, measures(item)] }
      ranks = MEASURES.to_h do |measure|
        [
          measure.key,
          percentile_ranks(values.transform_values { |row| row[measure.key] })
        ]
      end
      impressions = percentile_ranks(@content.items.to_h do |item|
        [item, (item.search_impressions if item.search_impressions.positive? && @content.searches_covered?)]
      end)
      values.map do |item, row|
        item_ranks = MEASURES.to_h do |measure|
          [measure.key, ranks[measure.key][item]]
        end.compact
        if item_ranks.any?
          score = (item_ranks.values.sum + UNKNOWN_RANK * (MEASURES.size - item_ranks.size)) / MEASURES.size
        end
        Row.new(
          item: item,
          values: row,
          ranks: item_ranks,
          score: score,
          # Seen often in search, yet weak: where effort pays back most.
          potential: (impressions[item] * (1 - score) if impressions[item] && score)
        )
      end
    end
  end

  # Every engine's together, so an entry one engine sends readers to isn't
  # marked down for another that doesn't.
  def measures(item)
    impressions = @content.searches_covered? ? item.search_impressions : 0
    {
      views: (item.views if item.views.positive?),
      like_rate: (item.likes.fdiv(item.views) if item.views >= BlogStats::MIN_VIEWS_FOR_RATE),
      clicks: (item.search_clicks if impressions.positive?),
      ctr: (item.search_clicks.fdiv(impressions) if impressions >= SearchSummary::MIN_IMPRESSIONS),
      performance: speeds[item.path]
    }
  end

  # Phones', as most readers come on one.
  def speeds
    @speeds ||= Google::PageSpeed::Result.where(strategy: "mobile", :performance.ne => nil)
                  .pluck(:page_path, :performance)
                  .to_h
  end

  # Ties share the middle of the places they span, so equal values rank
  # equally whatever order they came in.
  def percentile_ranks(values)
    known = values.compact
    return {} if known.empty?
    return known.transform_values { 1.0 } if known.size == 1

    sorted = known.values.sort
    ties = sorted.tally
    known.transform_values do |value|
      below = sorted.bsearch_index { |other| other >= value }
      (below + (ties[value] - 1) / 2.0) / (sorted.size - 1)
    end
  end
end
