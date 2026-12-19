# encoding: UTF-8

module SearchInsightsHelper
  def search_page_link(search, path)
    blog_page_link(search.page_names[path] || path, page_view_path(path), live: path, truncate: true)
  end

  # A page with clicks but no visits, or the reverse, is where the two part,
  # and ranking by either count alone would leave it out.
  def engine_visit_paths(pages, landed)
    (pages.keys | landed.keys).compact.sort_by do |path|
      [-[pages[path]&.clicks.to_i, landed.fetch(path, 0)].max, path]
    end.first(10)
  end

  # A day not uploaded would otherwise read as one with no AI impressions.
  def ai_impression_shares(ai_daily, impressions)
    ai_daily.zip(impressions).map do |shown, seen|
      (shown.to_f / seen * 100).round(1) if shown && seen.to_i.positive?
    end
  end
end
