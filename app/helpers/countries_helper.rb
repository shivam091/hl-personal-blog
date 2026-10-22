# encoding: UTF-8

module CountriesHelper
  def country_label(code)
    if code.is_a?(CountryCodes::Except)
      return "every country except #{country_label(code.code)}"
    end

    code = CountryCodes.normalise(code)
    return "Unknown" if code == CountryCodes::UNKNOWN

    "#{country_flag(code)} #{code}"
  end

  # The map marks places without an ISO code, such as N. Cyprus, with a
  # longer one, which would come out as a string of stray letters.
  def country_flag(code)
    return "" unless code.to_s.match?(/\A[a-z]{2}\z/i)

    code.to_s.upcase.chars.map do |char|
      (char.ord + 127_397).chr(Encoding::UTF_8)
    end.join
  end
end
