# encoding: UTF-8

module CountriesHelper
  def country_label(code)
    code = CountryCodes.normalise(code)
    return "Unknown" if code == CountryCodes::UNKNOWN

    "#{country_flag(code)} #{code}"
  end

  def country_flag(code)
    code.to_s.upcase.chars.map { |char| (char.ord + 127_397).chr(Encoding::UTF_8) }.join
  end
end
