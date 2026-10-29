# encoding: UTF-8

# For records the blog stamps with the sender's country, so one it couldn't
# place counts as Unknown on every screen, whichever way that was stored.
module FromCountry
  extend ActiveSupport::Concern

  included do
    # Case-insensitive, as older records hold codes in lowercase.
    scope :from_country, ->(code) {
      if code == CountryCodes::UNKNOWN
        where(:country.not => CountryCodes::KNOWN)
      else
        where(country: /\A#{Regexp.escape(code)}\z/i)
      end
    }
  end

  def country_code
    CountryCodes.normalise(country)
  end
end
