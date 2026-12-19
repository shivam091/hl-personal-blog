# encoding: UTF-8

class PageConsent
  # "unset" can't be named any closer, since those views were counted before the states were told apart.
  STATES = {
    "granted" => "Granted",
    "denied" => "Denied",
    "pending" => "Pending",
    "default" => "No banner needed",
    "unresolved" => "Region not known",
    "unset" => "Unknown"
  }.freeze

  attr_reader :page_view, :period

  def initialize(page_view, period)
    @page_view = page_view
    @period = period
  end

  # A state with no views is left out, so the doughnut's list names only what readers actually did.
  def states
    counts = page_view.consent_within(period)
    STATES.filter_map do |key, name|
      [name, counts[key]] if counts[key].positive?
    end.to_h
  end

  def any?
    states.any?
  end
end
