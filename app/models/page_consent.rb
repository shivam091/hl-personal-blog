# encoding: UTF-8

# One page's views split by the reader's consent state over a period.
class PageConsent
  # The frontend's states, named as a reader would; "unset" is a view counted before they were told apart.
  STATES = {
    "granted" => "Granted", "denied" => "Denied", "pending" => "Pending", "default" => "No banner needed",
    "unresolved" => "Region not known", "unset" => "Unknown"
  }.freeze

  attr_reader :page_view, :period

  def initialize(page_view, period)
    @page_view = page_view
    @period = period
  end

  # A state with no views is left out, so the doughnut's list names only what readers actually did.
  def states
    counts = page_view.consent_within(period)
    STATES.filter_map { |key, name| [name, counts[key]] if counts[key].positive? }.to_h
  end

  def any?
    states.any?
  end
end
