# encoding: UTF-8

# How an entry did over its first days against the blog's typical entry at
# the same age, so a launch that's lagging is noticed while there's still
# time to share it again, and one that's flying is known to be worth
# following up.
class LaunchReport
  # A week says how the launch went; a month, whether it kept going.
  AGES = [7, 30].freeze
  # Within this share of typical either way, an entry reads as typical, so
  # ordinary scatter isn't called a hit or a miss.
  TYPICAL_BAND = 0.2

  Measure = Struct.new(
    :label,
    :value,
    :typical,
    :settled,
    keyword_init: true
  ) do
    def ratio
      value.fdiv(typical) if typical&.positive?
    end

    def verdict
      return if ratio.nil?

      case
      when ratio >= 1 + TYPICAL_BAND then :above
      when ratio <= 1 - TYPICAL_BAND then :below
      else :typical
      end
    end
  end

  attr_reader :entry, :age, :path

  def initialize(entry, age, today: Date.current)
    @entry = entry
    @age = age
    @today = today
    @published = entry.published_at.in_time_zone.to_date
    @path = IndexCoverage.path_of(entry.url)
    @slug = slug_of(@path)
  end

  def days
    @published..(@published + age - 1)
  end

  def measures
    @measures ||= [views, likes, *search_figures, mixpanel_views]
  end

  # From the same days as Mixpanel views, so the two lines describe one window.
  def mixpanel_share
    return @mixpanel_share if defined?(@mixpanel_share)

    @mixpanel_share = LaunchMixpanelShare.new(@slug, days).share
  end

  def summary
    views = measures.first

    case views.verdict
    when :above   then "ahead of the typical entry"
    when :below   then "behind the typical entry"
    when :typical then "about as read as the typical entry"
    else               "too few earlier entries to compare with"
    end
  end

  private

  def curve
    @curve ||= LaunchCurve.new(
      PageView.where(_id: @slug).first ||
        PageView.new(slug: @slug),
      entry,
      today: @today
    )
  end

  # By path, as that's all the search engines and Mixpanel know an entry by.
  def peers
    @peers ||= curve.peers.map do |page_view, published|
      [page_view.slug, published]
    end
  end

  def views
    typical = curve.typical

    Measure.new(
      label: "Views",
      value: curve.views[age - 1].to_i,
      typical: typical&.fetch(age - 1),
      settled: true
    )
  end

  # Peers published before likes were dated would read as having had none.
  def likes
    first = PageLike.first_day
    covered = first ? peers.select { |_, published| published >= first } : []
    by_slug = PageLike.where(:slug.in => [@slug, *covered.map(&:first)])
                .only(:slug, :countriesByDay)
                .index_by(&:slug)
    total = ->(slug, published) {
      window(published).sum do |date|
        by_slug[slug]&.likes_by_day&.fetch(date.iso8601, 0).to_i
      end
    }

    Measure.new(
      label: "Likes",
      value: total.(@slug, @published),
      typical: typical(covered.map { |slug, published| total.(slug, published) }),
      settled: true
    )
  end

  def search_figures
    google = Google::SearchConsole::Stat.page_totals
    # Left out until first synced, so neither reads as sending nobody.
    others = {"Bing" => Bing::Stat.pages, "Yandex" => Yandex::Stat.pages}.select do |_, scope|
      scope.exists?
    end
    {"Google" => google, **others}.flat_map do |name, scope|
      %i[clicks impressions].map do |field|
        daily_measure("#{name} #{field}", scope) do |paths, dates|
          scope.klass.grouped(
            scope.where(:page_path.in => paths, date: dates),
            by: %i[page_path date]
          ).map do |row|
            [row[:page_path], row[:date], row.public_send(field)]
          end
        end
      end
    end
  end

  # Counted from the page_viewed events, as Mixpanel::Summary counts a page's views.
  def mixpanel_views
    daily_measure("Mixpanel views", Mixpanel::Event) do |paths, dates|
      scope = Mixpanel::Event.human.where(
        name: Mixpanel::Event::PAGE_VIEW,
        date: dates,
        :path.in => paths
      )
      Mixpanel::Event.collection.aggregate([
        {"$match" => scope.selector},
        {
          "$group" => {
            "_id" => {
              "path" => "$path",
              "date" => "$date"
            },
            "views" => {"$sum" => 1}
          }
        }
      ]).map { |row| [row["_id"]["path"], row["_id"]["date"], row["views"]] }
    end
  end

  # Peers published before a source was first synced would read as having
  # had none, so only those it covered from their first day count. Not
  # settled while the source hasn't reached the window's last day, as
  # Search Console fills in recent days late and Mixpanel can take events
  # days late. Paths are asked for with and without a trailing slash, since
  # Google names a page however it was linked.
  def daily_measure(label, scope)
    first, last = scope.min(:date)&.to_date, scope.max(:date)&.to_date
    covered = first ? peers.select { |_, published| published >= first } : []
    paths = [@slug, *covered.map(&:first)].flat_map do |slug|
      [slug, "#{slug.chomp("/")}/"]
    end.uniq
    from = [@published, *covered.map(&:last)].min
    totals = yield(paths, from..days.last).each_with_object(Hash.new(0)) do |(path, date, count), sums|
      sums[[slug_of(path), date.to_date]] += count.to_i
    end
    total = ->(slug, published) {
      window(published).sum { |date| totals[[slug, date]] }
    }

    Measure.new(
      label: label,
      value: total.(@slug, @published),
      typical: typical(covered.map { |slug, published| total.(slug, published) }),
      settled: last.present? && last >= days.last
    )
  end

  def window(published)
    published..(published + age - 1)
  end

  def typical(values)
    return if values.size < LaunchCurve::MIN_POSTS

    Median.of(values).round
  end

  # Page views key pages without a trailing slash, as the blog stores them.
  def slug_of(path)
    path.to_s.chomp("/").presence || "/"
  end
end
