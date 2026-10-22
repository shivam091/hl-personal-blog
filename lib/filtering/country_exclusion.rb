# encoding: UTF-8

class Filtering
  # Part of the country filter itself, so a screen narrowed by country can
  # leave one out without being built for it.
  module CountryExclusion
    PARAM = :ex_country

    # With a country picked, there's no other left to leave out. Upcased, as
    # a code typed into the URL may not be.
    def read(params)
      picked = super({name => upcased(params[name])})
      unless picked[name]
        left_out = params[PARAM].to_s.upcase.presence_in(values)
      end
      {**picked, PARAM => left_out}
    end

    def country(values)
      if values[PARAM]
        CountryCodes::Except.new(values[PARAM])
      else
        values[name]
      end
    end

    # Records the blog stamps hold an unknown country in several ways, which
    # only their own scope knows.
    def apply(scope, values)
      country = country(values)
      return super if country.nil? || country.is_a?(Array)
      return scope.from_country(country) if scope.respond_to?(:from_country)

      scope.where(field => CountryCodes.criterion(country))
    end

    def chips(values)
      return super unless values[PARAM]

      [["#{label}: not #{choice_label(values[PARAM])}", PARAM]]
    end

    private

    def upcased(codes)
      return codes.map { |code| upcased(code) } if codes.is_a?(Array)

      codes.to_s.upcase
    end
  end
end
