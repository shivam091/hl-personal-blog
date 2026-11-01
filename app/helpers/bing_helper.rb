# encoding: UTF-8

module BingHelper
  # A search with url: lists only that address, so whether Bing has the page
  # shows without signing in to Webmaster Tools.
  def bing_index_link(url, label:)
    link_to(icon("search-check", size: 12), "https://www.bing.com/search?#{{q: "url:#{url}"}.to_query}",
      target: "_blank", rel: "noopener", title: "Check in Bing's index",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS, aria: {label: label})
  end
end
