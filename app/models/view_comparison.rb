# encoding: UTF-8

# The blog's own view counts set against Mixpanel's, page by page, so it's
# known how far Mixpanel's figures can be trusted.
class ViewComparison
  CSV_HEADERS = ["Page", "Blog views", "Mixpanel views", "Difference"].freeze
  # Below this many of the blog's views, Mixpanel's share of them swings on a
  # handful of readers.
  MIN_VIEWS = 20

  def initialize(blog_stats, mixpanel, within: nil)
    @blog_stats = blog_stats
    @mixpanel = mixpanel
    @within = within
  end

  # Nil unless a comparison is picked and either source counted something in
  # the days compared with, since every page would otherwise read as new.
  def previous
    return @previous if defined?(@previous)

    period = @blog_stats.period
    earlier = self.class.new(
      @blog_stats,
      @mixpanel,
      within: period.previous
    ) if period.compare? && !@within
    @previous = (earlier if earlier&.rows&.any?)
  end

  def previous_by_path
    @previous_by_path ||= previous&.rows&.to_h do |path, blog, mixpanel, difference|
      [path, [blog, mixpanel, difference]]
    end
  end

  # The difference is a share of the blog's own count, so a small page losing
  # views to blocked tracking or bot filtering shows as clearly as a big one.
  # Busiest first, so the gaps that cost the most views lead.
  def rows
    @rows ||= begin
      within = @within || @blog_stats.period
      own = @blog_stats.by_page(:views, within, dates: @mixpanel.days_with_data(within))
      tracked = @mixpanel.pages(within).transform_values(&:views)
      (own.keys | tracked.keys).map do |path|
        blog = own.fetch(path, 0)
        mixpanel = tracked.fetch(path, 0)
        [path, blog, mixpanel, (mixpanel.fdiv(blog) - 1 if blog.positive?)]
      end.sort_by { |path, blog, mixpanel, _| [-[blog, mixpanel].max, path] }
    end
  end

  # Only over the days Mixpanel has synced, so one it hasn't reached doesn't
  # read as views it missed.
  def share
    return @share if defined?(@share)

    within = @within || @blog_stats.period
    pairs = @blog_stats.daily(:views, within).zip(@mixpanel.daily_views(within)).select do |_, mixpanel|
      mixpanel
    end
    blog = pairs.sum { |views, _| views.to_i }
    @share = (pairs.sum(&:last).fdiv(blog) if blog.positive?)
  end

  def to_csv
    CSV.generate do |csv|
      csv << [*CSV_HEADERS, *("Difference before" if previous)]
      rows.each do |path, blog, mixpanel, difference|
        before = previous_by_path&.[](path) || []
        csv << [path, CompareChange.cell(blog, before[0], compare: !previous.nil?), CompareChange.cell(mixpanel, before[1], compare: !previous.nil?),
          difference&.round(4), *(before[2]&.round(4) if previous)]
      end
    end
  end
end
