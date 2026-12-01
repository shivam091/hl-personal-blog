# encoding: UTF-8

module Yandex
  # Every check Yandex runs on the site, passed or not, as it stands now.
  class SiteProblem
    include Mongoid::Document
    include YandexListed

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_site_problems"

    # Most serious first, so what needs fixing soonest tops the list.
    SEVERITIES = {"FATAL" => "Fatal", "CRITICAL" => "Critical", "POSSIBLE_PROBLEM" => "Possible problem", "RECOMMENDATION" => "Recommendation"}.freeze
    PRESENT = "PRESENT"
    ABSENT = "ABSENT"
    # In the words of Yandex's docs, so a problem can be looked up there.
    LABELS = {
      "DISALLOWED_IN_ROBOTS" => "robots.txt keeps Yandex off the site",
      "DNS_ERROR" => "Couldn't reach the server because of a DNS error",
      "MAIN_PAGE_ERROR" => "The home page returns an error",
      "THREATS" => "Security threats were found",
      "CONNECT_FAILED" => "Couldn't connect to the server",
      "SLOW_AVG_RESPONSE_TIME" => "The server is slow to answer",
      "SSL_CERTIFICATE_ERROR" => "The SSL certificate is set up wrong",
      "URL_ALERT_4XX" => "Pages answer with 4xx errors",
      "URL_ALERT_5XX" => "Pages answer with 5xx errors",
      "DOCUMENTS_MISSING_DESCRIPTION" => "Many pages have no meta description",
      "DOCUMENTS_MISSING_TITLE" => "Many pages have no title",
      "DUPLICATE_CONTENT_ATTRS" => "Pages share the same title or description",
      "DUPLICATE_PAGES" => "Pages duplicate each other",
      "TOO_MANY_PAGE_DUPLICATES" => "Too many duplicate pages",
      "ERROR_IN_ROBOTS_TXT" => "robots.txt has errors",
      "NO_ROBOTS_TXT" => "robots.txt wasn't found",
      "ERRORS_IN_SITEMAPS" => "The sitemap has errors",
      "NO_SITEMAPS" => "Yandex has no sitemap to use",
      "NO_SITEMAP_MODIFICATIONS" => "The sitemap hasn't changed for a long time",
      "MAIN_MIRROR_IS_NOT_HTTPS" => "The main address isn't HTTPS",
      "MAIN_PAGE_REDIRECTS" => "The home page redirects to another site",
      "SOFT_404" => "Missing pages don't answer with a 404",
      "TOO_MANY_DOMAINS_ON_SEARCH" => "Subdomains show in search",
      "INSIGNIFICANT_CGI_PARAMETER" => "URL parameters make duplicate pages",
      "FAVICON_ERROR" => "The favicon couldn't be loaded",
      "FAVICON_PROBLEM" => "No favicon was found",
      "BIG_FAVICON_ABSENT" => "There's no large favicon",
      "NOT_MOBILE_FRIENDLY" => "The site isn't suited to phones",
      "NO_REGIONS" => "No region is set for the site",
      "NOT_IN_SPRAV" => "The site isn't in Yandex's business directory",
      "NO_METRIKA_COUNTER" => "Yandex Metrica's tag has an error",
      "NO_METRIKA_COUNTER_BINDING" => "Yandex Metrica isn't linked",
      "NO_METRIKA_COUNTER_CRAWL_ENABLED" => "Crawling through Yandex Metrica is off"
    }.freeze

    field :code, type: String
    field :severity, type: String
    field :state, type: String
    field :changed_at, type: Time

    index({code: 1}, {unique: true})

    class << self
      def by_severity
        order = SEVERITIES.keys
        listed.sort_by { |problem| [order.index(problem.severity) || order.size, problem.label] }
      end
    end

    # A check Yandex adds later still reads as words.
    def label
      LABELS.fetch(code) { code.to_s.humanize }
    end

    def severity_label
      SEVERITIES.fetch(severity) { severity.to_s.humanize }
    end

    def found?
      state == PRESENT
    end

    def passed?
      state == ABSENT
    end
  end
end
