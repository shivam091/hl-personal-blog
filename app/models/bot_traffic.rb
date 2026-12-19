# encoding: UTF-8

# Not proof of who sent a bot, since a name is only its own word and a country
# only where its server is.
class BotTraffic
  def initialize(period, page_views: nil, only: nil, except: nil)
    @period = period
    @page_views = page_views ||
                    PageView.only(:slug, :botsByDay, :botSourcesByDay)
    @only = only
    @except = except
  end

  def hits
    totals.last
  end

  # A hit without a country can't be put in the ones picked.
  def unnamed
    [hits - totals.first, 0].max
  end

  def any?
    cells.any?
  end

  def first_day
    @first_day ||= PageView.bot_sources_first_day
  end

  def countries
    @countries ||= ranked { |(_, country), _| country }
  end

  def pages
    @pages ||= ranked { |(page, _), _| page }
  end

  def names
    @names ||= cells.each_value.with_object(Hash.new(0)) do |names, counts|
      names.each { |name, count| counts[name] += count }
    end
  end

  def names_for(page, country)
    cells.fetch([page, country], {})
  end

  def max
    @max ||= cells.each_value.map { |names| names.values.sum }.max.to_i
  end

  private

  def ranked
    counts = cells.each_with_object(Hash.new(0)) do |(key, names), sums|
      sums[yield(key, names)] += names.values.sum
    end
    counts.sort_by { |key, count| [-count, key] }.to_h
  end

  def totals
    load_sources unless @totals
    @totals
  end

  def cells
    load_sources unless @cells
    @cells
  end

  # Working each out alone would go over every page again.
  def load_sources
    @cells = Hash.new { |cells, key| cells[key] = Hash.new(0) }
    named = all = 0
    @page_views.each do |page_view|
      all += page_view.bots_within(@period)
      page_view.bot_sources_within(@period).each do |source, count|
        name, country = source.split("|", 2)
        code = CountryCodes.normalise(country)
        named += count
        if (@only.nil? || @only.include?(code)) &&
          CountryCodes.covers?(@except, code)
          @cells[[page_view.slug, code]][name] += count
        end
      end
    end
    @totals = [named, all]
  end
end
