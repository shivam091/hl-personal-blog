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
      elsif code == CountryCodes::Except.new(CountryCodes::UNKNOWN)
        where(country: CountryCodes::KNOWN)
      elsif code.is_a?(CountryCodes::Except)
        where(:country.not => /\A#{Regexp.escape(code.code)}\z/i)
      else
        where(country: /\A#{Regexp.escape(code)}\z/i)
      end
    }
  end

  def country_code
    CountryCodes.normalise(country)
  end
end
