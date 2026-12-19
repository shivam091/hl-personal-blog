# encoding: UTF-8

class ConsentStats
  # "pending" is a reader the banner was due to ask who hasn't answered; "default" needs no banner;
  # "unresolved" is kept apart from "pending" so a slow region lookup isn't read as a banner that failed to appear;
  # "unset" is how views were recorded before pending and default were told apart.
  STATES = %w[granted denied pending default unresolved unset].freeze
  # Short enough for a chart's key.
  STATE_NAMES = {
    "granted" => "Accepted",
    "denied" => "Declined",
    "pending" => "Banner due",
    "default" => "No banner needed",
    "unresolved" => "Region not known",
    "unset" => "Unknown"
  }.freeze

  # "changed" is on top of the granted or denied it led to, so it is never added to
  # them as a fourth answer.
  Funnel = Struct.new(
    :country,
    :shown,
    :granted,
    :denied,
    :changed,
    keyword_init: true
  ) do
    def answered
      granted + denied
    end

    # Floored, as an answer given through the privacy policy needs no banner.
    def no_answer
      [shown - answered, 0].max
    end

    def acceptance_rate
      granted.fdiv(answered) if answered.positive?
    end
  end

  # Views with no country count too, since the frontend used to give those readers no banner at
  # all.
  BannerHealth = Struct.new(
    :shown,
    :pending_views,
    :views,
    :unknown_country_views,
    keyword_init: true
  ) do
    # Each impression is one browser session, so a reader's pending views per impression show how many pages a
    # banner sat unanswered through; a figure that keeps climbing means the banner stopped appearing.
    def pending_per_banner
      pending_views.fdiv(shown) if shown.positive?
    end

    def unknown_country_share
      unknown_country_views.fdiv(views) if views.positive?
    end
  end

  attr_reader :period, :country

  def initialize(period, country: nil)
    @period = period
    @country = country
  end

  # Busiest banner first, so the countries that matter lead.
  def countries
    @countries ||= begin
      rows = totals_by_country.map { |code, events| funnel(code, events) }
      rows.select! { |row| CountryCodes.covers?(country, row.country) }
      rows.sort_by { |row| [-row.shown, row.country] }
    end
  end

  def total
    funnel("All", countries.each_with_object(Hash.new(0)) do |row, sums|
      row.to_h.except(:country).each do |event, count|
        sums[event.to_s] += count
      end
    end)
  end

  def any?
    ConsentChoice.within(period).exists?
  end

  def recording_since
    ConsentChoice.first_day
  end

  # Every country together, since the frontend doesn't split these views by country.
  def views_by_state
    daily_states.values.each_with_object(Hash.new(0)) do |states, sums|
      states.each { |state, count| sums[state] += count }
    end
  end

  def tracked_views
    views_by_state.values.sum
  end

  def views_tracked_since
    PageView.consent_first_day
  end

  # Every country, as the views the banner is due on aren't split by one.
  def banner_health
    blog = BlogStats.new(period)
    by_country = blog.by_country(:views)
    BannerHealth.new(
      shown: ConsentChoice.within(period).sum do |choice|
        choice.countries.values.sum { |events| events["shown"].to_i }
      end,
      pending_views: views_by_state["pending"],
      views: by_country.values.sum,
      unknown_country_views: by_country.fetch(BlogStats::UNKNOWN_COUNTRY, 0)
    )
  end

  def to_csv
    CSV.generate do |csv|
      csv << ["Country", "Banner shown", "Accepted", "Declined", "No answer", "Changed mind", "Acceptance rate"]
      (countries + [total]).each do |row|
        csv << [row.country, row.shown, row.granted, row.denied, row.no_answer, row.changed, row.acceptance_rate&.round(4)]
      end
    end
  end

  private

  def daily_states
    @daily_states ||= PageView.consent_daily(period)
  end

  def totals_by_country
    ConsentChoice.within(period).each_with_object(Hash.new do |hash, code|
      hash[code] = Hash.new(0)
    end) do |choice, totals|
      choice.countries.each do |code, events|
        events.each do |event, count|
          totals[CountryCodes.normalise(code)][event] += count.to_i
        end
      end
    end
  end

  def funnel(code, events)
    Funnel.new(
      country: code,
      shown: events["shown"].to_i,
      granted: events["granted"].to_i,
      denied: events["denied"].to_i,
      changed: events["changed"].to_i
    )
  end
end
