# encoding: UTF-8

module BingHelper
  BING_WEBMASTER_URL = "https://www.bing.com/webmasters"

  # For the site the figures are synced from, so what opens is where they
  # came from.
  def bing_webmaster_url(report, **query)
    site = Bing::ApiClient.site_url
    "#{BING_WEBMASTER_URL}/#{report}?#{{siteUrl: site, **query}.to_query}" if site
  end

  # A search with url: lists only that address, so whether Bing has the page
  # shows without signing in to Webmaster Tools.
  def bing_index_link(url, label:)
    link_to(icon("search-check", size: 12), "https://www.bing.com/search?#{{q: "url:#{url}"}.to_query}",
      target: "_blank", rel: "noopener", title: "Check in Bing's index",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS, aria: {label: label})
  end
end
