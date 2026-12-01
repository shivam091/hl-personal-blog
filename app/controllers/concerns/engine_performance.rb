# encoding: UTF-8

# Bing and Yandex keep pages and queries in reports of their own, so a search
# some breakdowns can't answer must find nothing rather than be ignored. Has
# to be included after DailyReport, or its methods would override these.
module EnginePerformance
  extend ActiveSupport::Concern
  include BreakdownCards

  private

  def shared_search_fields
    @shared_search_fields ||= [
      DailyReport::PATH_SEARCH,
      Filtering::Match.new(
        :query,
        field: :query,
        label: "Query",
        placeholder: "e.g. css grid"
      )
    ]
  end

  def breakdown_criteria
    criteria = super
    unanswerable_search ? criteria.where(:_id.in => []) : criteria
  end

  # A day has no counterpart in the period before, so it has no change to show.
  def previous_rows
    super unless @breakdown.key == "days"
  end
end
