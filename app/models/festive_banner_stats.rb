# encoding: UTF-8

# How readers treated the festive banner over a period: shown once per
# browser session, then closed, its link followed, or kept open. It greets
# every reader, consent or not, so these counts are the only place its closes
# show up; Mixpanel never hears of them.
class FestiveBannerStats
  # Below this many banners shown, one close moves the rate by ten points or
  # more, so the rate is left out rather than read as a verdict.
  MIN_SHOWN_FOR_RATE = 10
  # Kept here because the frontend's list of occasions is TypeScript this app
  # can't read. An id missing here, for a festival added since, falls back to
  # its own words, so a new festival still shows before it's named.
  OCCASION_NAMES = {
    "portfolio-anniversary" => "Portfolio anniversary",
    "new-year" => "New Year's Day",
    "lohri" => "Lohri",
    "makar-sankranti" => "Makar Sankranti / Pongal",
    "republic-day" => "Republic Day (India)",
    "australia-day" => "Australia Day",
    "chinese-new-year" => "Chinese New Year",
    "carnival" => "Carnival (Brazil)",
    "valentines-day" => "Valentine's Day",
    "st-patricks-day" => "St. Patrick's Day",
    "nowruz" => "Nowruz",
    "holi" => "Holi",
    "eid-al-fitr" => "Eid al-Fitr",
    "april-fools-day" => "April Fools' Day",
    "baisakhi" => "Baisakhi",
    "songkran" => "Songkran",
    "may-day" => "May Day",
    "cinco-de-mayo" => "Cinco de Mayo",
    "eid-al-adha" => "Eid al-Adha",
    "vesak" => "Vesak",
    "juneteenth" => "Juneteenth",
    "canada-day" => "Canada Day",
    "bastille-day" => "Bastille Day",
    "independence-day" => "Independence Day (India)",
    "parsi-new-year" => "Parsi New Year",
    "eid-milad" => "Eid Milad un-Nabi",
    "raksha-bandhan" => "Raksha Bandhan",
    "janmashtami" => "Janmashtami",
    "ganesh-chaturthi" => "Ganesh Chaturthi",
    "onam" => "Onam",
    "oktoberfest" => "Oktoberfest",
    "chuseok" => "Chuseok",
    "mid-autumn-festival" => "Mid-Autumn Festival",
    "gandhi-jayanti" => "Gandhi Jayanti",
    "navratri" => "Navratri",
    "durga-puja" => "Durga Puja",
    "dussehra" => "Dussehra",
    "karwa-chauth" => "Karwa Chauth",
    "diwali" => "Diwali",
    "thanksgiving" => "Thanksgiving (US)",
    "bhai-dooj" => "Bhai Dooj",
    "chhath-puja" => "Chhath Puja",
    "guru-nanak-jayanti" => "Guru Nanak Jayanti",
    "halloween" => "Halloween",
    "day-of-the-dead" => "Day of the Dead",
    "guy-fawkes-night" => "Guy Fawkes Night",
    "christmas" => "Christmas",
    "new-years-eve" => "New Year's Eve",
    "boxing-day" => "Boxing Day",
    "hanukkah" => "Hanukkah",
    "kwanzaa" => "Kwanzaa"
  }.freeze
  # The themes the banner is drawn in, each with colours of its own; the
  # frontend files anything else under unknown.
  THEME_NAMES = {
    "light" => "Light",
    "dark" => "Dark",
    "soft-dark" => "Soft dark",
    "unknown" => "Unknown"
  }.freeze
  # Named as the frontend's own reports name them, so a page type reads the
  # same here as in Mixpanel.
  PAGE_TYPE_NAMES = {
    "home" => "Home",
    "post" => "Post",
    "tutorial" => "Tutorial",
    "snippet" => "Snippet",
    "series" => "Series",
    "contact" => "Contact",
    "portfolio_index" => "Goodies index",
    "listing" => "Listing",
    "other" => "Other page",
    "unknown" => "Unknown"
  }.freeze

  # One shape for an occasion, a country and the total, so every table and
  # the CSV read the same fields. "revealed" and "closed_*" are on top of the
  # shown and closed they belong to, never added to them.
  Funnel = Struct.new(
    :key,
    :shown,
    :closed,
    :closed_fast,
    :closed_mid,
    :closed_slow,
    :closed_first_page,
    :closed_unsaved,
    :revealed,
    :suppressed,
    :link,
    keyword_init: true
  ) do
    # Floored, as a banner closed in one tab is swapped out in the reader's
    # other tabs without a close of its own, and can be shown in each first.
    def kept_open
      [shown - closed, 0].max
    end

    def close_rate
      closed.fdiv(shown) if shown >= MIN_SHOWN_FOR_RATE
    end

    # Closed within three seconds, too soon to have read the wish: the share
    # that says the banner is in the way rather than unwanted once read.
    def fast_share
      closed_fast.fdiv(closed) if closed.positive?
    end

    def first_page_share
      closed_first_page.fdiv(closed) if closed.positive?
    end

    # Its close only lasts the visit, so the banner greets these readers again
    # next time however often they close it.
    def unsaved_share
      closed_unsaved.fdiv(closed) if closed.positive?
    end

    def link_rate
      link.fdiv(shown) if shown >= MIN_SHOWN_FOR_RATE
    end
  end

  # Devices and themes are counted apart from countries, so these only know
  # shown and closed, over every country.
  Split = Struct.new(:key, :shown, :closed, keyword_init: true) do
    def close_rate
      closed.fdiv(shown) if shown >= MIN_SHOWN_FOR_RATE
    end
  end

  FUNNEL_EVENTS = (Funnel.members - [:key]).map(&:to_s).freeze

  class << self
    def occasion_name(id)
      OCCASION_NAMES.fetch(id) { id.to_s.tr("-", " ").capitalize }
    end
  end

  attr_reader :period, :country

  def initialize(period, country: nil)
    @period = period
    @country = country
  end

  # Most shown first, so the festivals readers saw most lead.
  def occasions
    @occasions ||= by_occasion.map do |id, countries|
      funnel(id, sum_counts(countries.values))
    end.sort_by { |row| [-row.shown, row.key] }
  end

  # Most shown first, so the countries that matter lead.
  def countries
    @countries ||= by_occasion.values.each_with_object(
      Hash.new { |hash, code| hash[code] = [] }
    ) do |countries, rows|
      countries.each { |code, counts| rows[code] << counts }
    end.map do |code, counts|
      funnel(code, sum_counts(counts))
    end.sort_by { |row| [-row.shown, row.key] }
  end

  def total
    @total ||= funnel("All", sum_counts(occasions.map do |row|
      row.to_h.except(:key)
    end))
  end

  # Days each occasion was shown on, as a festival's days set its totals in
  # proportion: a nine-day Navratri has more chances to be closed than a
  # one-day Lohri.
  def days_shown
    @days_shown ||= days.each_with_object(Hash.new(0)) do |day, counts|
      day.occasions.each do |id, splits|
        shown = splits.fetch("countries", {}).sum do |code, events|
          code = CountryCodes.normalise(code)
          next 0 unless CountryCodes.covers?(country, code)

          events["shown"].to_i
        end
        counts[id] += 1 if shown.positive?
      end
    end
  end

  # Summed over every occasion, as a line for each of some fifty festivals
  # would bury the question of how the banner as a whole is treated. Nil
  # before recording began, so the chart doesn't draw the days before the
  # banner was counted as days nobody closed it.
  def daily(event)
    by_day = daily_counts
    since = recording_since
    period.from.upto(period.to).map do |date|
      next if since.nil? || date < since

      by_day.dig(date, event.to_s).to_i
    end
  end

  # So a jump in the chart can be put down to the festival that started then,
  # which only the first day each was shown can say.
  def first_days
    first = days.each_with_object({}) do |day, starts|
      day.occasions.each do |id, splits|
        shown = splits.fetch("countries", {}).values.sum do |events|
          events["shown"].to_i
        end
        starts[id] ||= Date.iso8601(day.day) if shown.positive?
      end
    end
    first.each_with_object({}) do |(id, date), markers|
      (markers[date] ||= []) << self.class.occasion_name(id)
    end
  end

  def devices
    @devices ||= splits("devices")
  end

  def themes
    @themes ||= splits("themes")
  end

  # Where closes happened, by the kind of page. Impressions are counted once
  # per session, on whichever page came first, so there is no per-page shown
  # to set these against: the figures are shares of closes, not rates.
  def closes_by_page
    @closes_by_page ||= days.each_with_object(Hash.new(0)) do |day, counts|
      day.occasions.each_value do |occasion_splits|
        occasion_splits.fetch("pages", {}).each do |page, events|
          counts[page] += events["closed"].to_i
        end
      end
    end.sort_by { |page, count| [-count, page] }.to_h
  end

  def any?
    FestiveBannerDay.within(period).exists?
  end

  def recording_since
    FestiveBannerDay.first_day
  end

  def to_csv
    CSV.generate do |csv|
      csv << [
        "Occasion",
        "Days shown",
        "Shown",
        "Closed",
        "Close rate",
        "Closed within 3s",
        "Closed on first page",
        "Took a closed one's place",
        "Seen again after closing",
        "Link clicks",
        "Closes not saved"
      ]
      rows = occasions.map do |row|
        [self.class.occasion_name(row.key), days_shown[row.key], row]
      end
      (rows + [["All", nil, total]]).each do |name, days, row|
        csv << [
          name,
          days,
          row.shown,
          row.closed,
          row.close_rate&.round(4),
          row.closed_fast,
          row.closed_first_page,
          row.revealed,
          row.suppressed,
          row.link,
          row.closed_unsaved
        ]
      end
    end
  end

  private

  def days
    @days ||= FestiveBannerDay.within(period).order(day: :asc).to_a
  end

  # The same country filter as the funnel, so the chart and the tiles agree.
  def daily_counts
    @daily_counts ||= days.to_h do |day|
      counts = sum_counts(day.occasions.values.flat_map do |splits|
        splits.fetch("countries", {}).filter_map do |code, events|
          code = CountryCodes.normalise(code)
          events if CountryCodes.covers?(country, code)
        end
      end)
      [Date.iso8601(day.day), counts]
    end
  end

  # Kept by country under each occasion, as every other figure is a sum of
  # these and the country filter has to apply before summing. The codes that
  # mean no country are put together, or they'd read as countries of their own.
  def by_occasion
    @by_occasion ||= days.each_with_object(nested_counts(2)) do |day, totals|
      day.occasions.each do |id, splits|
        splits.fetch("countries", {}).each do |code, events|
          code = CountryCodes.normalise(code)
          next unless CountryCodes.covers?(country, code)

          events.each { |event, count| totals[id][code][event] += count.to_i }
        end
      end
    end
  end

  # Over every country, as the frontend doesn't cross these with countries.
  def splits(field)
    days.each_with_object(nested_counts(1)) do |day, totals|
      day.occasions.each_value do |occasion_splits|
        occasion_splits.fetch(field, {}).each do |key, events|
          events.each { |event, count| totals[key][event] += count.to_i }
        end
      end
    end.map do |key, events|
      Split.new(key: key, shown: events["shown"], closed: events["closed"])
    end.sort_by { |row| [-row.shown, row.key] }
  end

  def sum_counts(counts)
    counts.each_with_object(Hash.new(0)) do |events, sums|
      events.each { |event, count| sums[event.to_s] += count.to_i }
    end
  end

  def funnel(key, events)
    counts = FUNNEL_EVENTS.to_h { |event| [event.to_sym, events[event].to_i] }
    Funnel.new(key: key, **counts)
  end

  # The frontend writes only the keys an event touched, so a count must be
  # addable at any depth without first making each level.
  def nested_counts(depth)
    return Hash.new(0) if depth.zero?

    Hash.new do |hash, key|
      hash[key] = nested_counts(depth - 1)
    end
  end
end
