# encoding: UTF-8

# Each engine is judged against its own click-through rates and its own
# earlier figures, since a place that earns many clicks on one can earn few on
# another.
class AllEnginesOpportunities < SearchOpportunities
  def initialize(period, engines:)
    @period = period
    @engines = engines.select(&:any?).to_h do |summary|
      [
        summary.class::NAME,
        SearchOpportunities.new(period, summary: summary)
      ]
    end
  end

  def any?
    @engines.any?
  end

  def together?
    true
  end

  def previous_synced?
    @engines.values.any?(&:previous_synced?)
  end

  # Without them named, an engine missing from the list would read as one no
  # page lost clicks on.
  def unsynced_before
    @engines.reject { |_, engine| engine.previous_synced? }.keys
  end

  def compared?(engine = nil)
    asked(engine).any?(&:compared?)
  end

  def pages_compared?(engine = nil)
    asked(engine).any?(&:pages_compared?)
  end

  def striking_distance(limit: 15)
    merged(limit, :query) do |engine|
      engine.striking_distance(limit: nil)
    end
  end

  def striking_pages(limit: 15)
    merged(limit, :page_path) do |engine|
      engine.striking_pages(limit: nil)
    end
  end

  def losing_pages(limit: 15)
    rows = @engines.values.flat_map do |engine|
      engine.losing_pages(limit: nil)
    end
    rows.sort_by { |row| [-row.lost, row.page_path.to_s, row.engine] }.first(limit || rows.size)
  end

  private

  def asked(engine)
    engine ? [@engines.fetch(engine)] : @engines.values
  end

  def merged(limit, name, &block)
    rows = @engines.values.flat_map(&block)
    rows.sort_by do |row|
      [-row.potential_clicks.to_i, -row.impressions, row[name].to_s, row.engine]
    end.first(limit || rows.size)
  end
end
