# encoding: UTF-8

module SearchInsightReportsHelper
  def search_page_link(search, path)
    blog_page_link(search.page_names[path] || path, page_view_path(path), live: path, truncate: true)
  end

  # The pages either counted most, so a page with clicks but no visits, or
  # the reverse, shows where the two part.
  def engine_visit_paths(pages, landed)
    (pages.keys | landed.keys).compact.sort_by { |path| [-[pages[path]&.clicks.to_i, landed.fetch(path, 0)].max, path] }.first(10)
  end

  # Left blank for a day without both figures, so a day not uploaded doesn't read as no AI impressions.
  def ai_impression_shares(ai_daily, impressions)
    ai_daily.zip(impressions).map { |shown, seen| (shown.to_f / seen * 100).round(1) if shown && seen.to_i.positive? }
  end
end
