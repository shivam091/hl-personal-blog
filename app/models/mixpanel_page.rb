# encoding: UTF-8

# How one page was read over a period, from Mixpanel's sessions, for the
# page's own view: the period's figures and, when compared, the earlier ones.
class MixpanelPage
  Figures = Struct.new(:views, :visitors, :sessions, :seconds_per_view, :mean_scroll, :read_through_rate, :goal_sessions,
    :stop_heading, :stops, keyword_init: true)

  attr_reader :path, :period

  # Named as Mixpanel names a path, so a slug with or without its slashes
  # finds the same page.
  def self.path_of(slug)
    path = slug.to_s.start_with?("/") ? slug.to_s : "/#{slug}"
    path.length > 1 ? path.chomp("/") : path
  end

  def initialize(slug, period, report: Mixpanel::Report.new(period))
    @path = self.class.path_of(slug)
    @period = period
    @report = report
  end

  def any?
    @report.any?
  end

  def current
    @current ||= figures(@report)
  end

  def previous
    return @previous if defined?(@previous)

    @previous = (figures(@report.previous) if @report.previous)
  end

  private

  def figures(report)
    row = report.page(path)
    # Where readers who didn't read through stopped, by the heading last on
    # screen; only the most common, as a long tail of one-offs says little.
    heading, stops = row&.headings&.max_by { |name, count| [count, name] }
    Figures.new(
      views: row&.views.to_i,
      visitors: row&.visitors.to_i,
      sessions: row&.sessions.to_i,
      seconds_per_view: row&.seconds_per_view,
      mean_scroll: row&.mean_scroll,
      read_through_rate: row&.read_through_rate,
      goal_sessions: report.sessions.count { |session| session.goals.any? && session.pages.any? { |page| page["path"] == path && !page["unviewed"] } },
      stop_heading: heading,
      stops: stops.to_i
    )
  end
end
