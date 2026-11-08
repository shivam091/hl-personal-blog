# encoding: UTF-8

# A site-wide consent figure for a period, set beside reports of the blog's readers.
class ConsentKpis
  def initialize(period)
    @period = period
  end

  # Of the readers who answered the banner, every country together; nil under the
  # per-country minimum, since a handful of answers swings it as much as one country's
  # would.
  def acceptance_rate(within = @period)
    granted = denied = 0
    ConsentChoice.within(within).each do |choice|
      choice.countries.each_value do |events|
        granted += events["granted"].to_i
        denied += events["denied"].to_i
      end
    end
    answered = granted + denied
    granted.fdiv(answered) if answered >= CountryBanners::MIN_ANSWERS_FOR_RATE
  end
end
