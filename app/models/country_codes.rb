# encoding: UTF-8

# The blog codes countries as ISO 3166-1 alpha-2 but Search Console as
# alpha-3 or by name, so everything is turned into alpha-2 to let the two
# sources be compared country by country.
class CountryCodes
  UNKNOWN = "ZZ"
  # The blog stores "UNKNOWN" for a reader it couldn't place, and Cloudflare
  # sends XX for one it has no data on, or T1 for Tor; none is a country.
  KNOWN = /\A(?!XX|ZZ)[A-Z]{2}\z/i

  # Stands wherever a picked country does, so leaving one out narrows the
  # same figures as picking one.
  Except = Data.define(:code)

  class << self
    def normalise(code)
      code.to_s.match?(KNOWN) ? code.upcase : UNKNOWN
    end

    def covers?(picked, code)
      case picked
      when nil then true
      when Except then picked.code != code
      else picked == code
      end
    end

    # Some sources store an unknown country as nothing at all, which leaving
    # out the code alone would keep.
    def criterion(picked)
      return picked unless picked.is_a?(Except)

      if picked.code == UNKNOWN
        {"$nin" => [nil, "", UNKNOWN]}
      else
        {"$ne" => picked.code}
      end
    end

    # Adds up counts keyed by the codes the blog stores, as one unknown reader
    # can be under any of several.
    def tally(counts)
      counts.each_with_object(Hash.new(0)) do |(code, count), totals|
        totals[normalise(code)] += count.to_i
      end
    end

    # Upcased because Search Console's API sends codes in lowercase.
    def from_iso3(code)
      by_iso3[code.to_s.upcase]
    end

    # Search Console's exported reports give names rather than codes.
    def from_name(name)
      by_name[name.to_s.strip]
    end

    # So a country can be searched for by any name it's known by, not only
    # its code.
    def names(code)
      countries.dig(code.to_s.upcase, "names") || []
    end

    private

    # Read once per process; the file never changes while the app runs.
    def countries
      @countries ||= YAML.load_file(Rails.root.join("config/countries.yml")).freeze
    end

    def by_iso3
      @by_iso3 ||= countries.to_h do |code, country|
        [country.fetch("iso3"), code]
      end.freeze
    end

    def by_name
      @by_name ||= countries.flat_map do |code, country|
        country.fetch("names").map { |name| [name, code] }
      end.to_h.freeze
    end
  end
end
