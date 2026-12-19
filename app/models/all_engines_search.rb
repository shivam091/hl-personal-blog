# encoding: UTF-8

# Every engine's searches as one list, so a topic seen a little on each isn't missed for being small on all of them.
class AllEnginesSearch
  Row = Struct.new(
    :query,
    :clicks,
    :impressions,
    :position,
    :by_engine,
    keyword_init: true
  )

  attr_reader :period

  def initialize(period, engines:)
    @period = period
    @engines = engines
  end

  def any?
    engines.any?
  end

  # Only once every engine reaches back, or one synced later would make each query look like it grew.
  def compared?
    any? && engines.all?(&:compared?)
  end

  def queries(within = period)
    @queries ||= {}
    @queries[within.key] ||= begin
      found = Hash.new { |hash, query| hash[query] = {} }
      engines.each do |engine|
        engine.queries(within).group_by { |row| normal(row[:query]) }.each do |query, rows|
          found[query][engine.class::NAME] = rows.max_by(&:impressions) if query.present?
        end
      end
      found.map { |query, by_engine| row(query, by_engine) }
    end
  end

  def previous_queries
    compared? ? queries(period.previous).index_by(&:query) : {}
  end

  # From the engine that shows the query most, since that's where a better page reaches the most readers.
  def ranking_pages(wanted)
    rows = queries.index_by(&:query).slice(*wanted).values
    pages = engines.to_h do |engine|
      name = engine.class::NAME
      [
        name,
        engine.ranking_pages(rows.filter_map do |row|
          row.by_engine[name]&.[](:query)
        end)
      ]
    end
    rows.to_h do |row|
      ranked = row.by_engine.sort_by do |name, found|
        [-found.impressions, name]
      end
      [
        row.query,
        ranked.lazy.filter_map { |name, found| pages[name][found[:query]] }.first
      ]
    end
  end

  # Only the engines that showed the query, so one that never names its pages can't hide what another says.
  def names_every_ranking_page?(query)
    shown_on = queries.find { |row| row.query == query }&.by_engine.to_h
    engines.all? do |engine|
      !shown_on.key?(engine.class::NAME) || engine.names_every_ranking_page?
    end
  end

  private

  def engines
    @synced ||= @engines.select(&:any?)
  end

  # No position, as each engine ranks the blog its own way and an average of them is a place on none.
  def row(query, by_engine)
    Row.new(
      query: query,
      clicks: by_engine.values.sum(&:clicks),
      impressions: by_engine.values.sum(&:impressions),
      by_engine: by_engine
    )
  end

  # The engines don't always report the same query in the same case.
  def normal(query)
    query.to_s.downcase.squish
  end
end
