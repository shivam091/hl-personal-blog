# encoding: UTF-8

# The blog codes countries as ISO 3166-1 alpha-2, so one rule says what
# counts as a country and what as Unknown on every screen.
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
  end
end
