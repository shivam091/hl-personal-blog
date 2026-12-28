# encoding: UTF-8

# Mixpanel's share of an entry's own views over its first days, set beside its Mixpanel views in the
# launch mail, so an entry read mostly by readers Mixpanel can't see doesn't look like a weak launch.
class LaunchMixpanelShare
  def initialize(slug, days)
    @slug = slug
    @days = days
  end

  # Nil when Mixpanel hasn't synced any of the days, or either side is too few views to judge.
  # Only the days Mixpanel has synced count on both sides, so a day it hasn't reached doesn't read as
  # missed.
  def share
    return @share if defined?(@share)

    @share = begin
      synced = Mixpanel::Event.where(date: @days.first..@days.last).distinct(:date).map do |date|
        date.to_date.iso8601
      end.to_set
      ours = (PageView.where(_id: @slug).first&.views_by_day || {}).sum do |day, count|
        synced.include?(day) ? count : 0
      end
      theirs = mixpanel_views
      if ours >= ViewComparison::MIN_VIEWS &&
        theirs >= ViewComparison::MIN_VIEWS
        theirs.fdiv(ours)
      end
    end
  end

  private

  # With or without a trailing slash, since Mixpanel names a page however it was linked.
  def mixpanel_views
    Mixpanel::Event.undeclared.where(
      name: Mixpanel::Event::PAGE_VIEW,
      :path.in => [@slug, "#{@slug.chomp("/")}/"].uniq,
      date: @days.first..@days.last
    ).count
  end
end
