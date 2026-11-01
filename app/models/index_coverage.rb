# encoding: UTF-8

class IndexCoverage
  class << self
    def path_of(url)
      URI.parse(url.to_s).path.presence || "/"
    rescue URI::InvalidURIError
      nil
    end
  end
end
