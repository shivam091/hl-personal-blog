# encoding: UTF-8

module BraveHelper
  SUBMIT_URL = "https://search.brave.com/submit-url"
  DASHBOARD_URL = "https://api-dashboard.search.brave.com"

  SUBMISSION_BADGES = {
    due: "bg-slate-100 text-slate-700", changed: "bg-amber-100 text-amber-800", removed: "bg-amber-100 text-amber-800",
    submitted: "bg-emerald-100 text-emerald-800", removal_sent: "bg-slate-100 text-slate-700",
    in_brave: "bg-sky-100 text-sky-800", gone: "bg-slate-100 text-slate-700"
  }.freeze

  # A search by hand, to settle a "Not found" the sync's own may have missed.
  def brave_index_link(url)
    link_to(icon("search-check", size: 12), "https://search.brave.com/search?#{{q: url}.to_query}",
      target: "_blank", rel: "noopener", title: "Check in Brave search",
      class: ApplicationHelper::EXTERNAL_LINK_CLASS, aria: {label: "Check #{url} in Brave search"})
  end

  def brave_found_badge(status)
    label, color = case status&.found
    when true then ["Found", "bg-emerald-100 text-emerald-800"]
    when false then ["Not found", "bg-amber-100 text-amber-800"]
    else ["Not checked", "bg-slate-100 text-slate-700"]
    end
    tag.span(label, class: "#{BingHelper::BADGE_CLASS} #{color}")
  end

  def brave_submission_badge(page, status)
    state = Brave::PageStatus.state(page.last_modified_at, page.removed_from_sitemap_at, status)
    tag.span(Brave::PageStatus::STATES.fetch(state), class: "#{BingHelper::BADGE_CLASS} #{SUBMISSION_BADGES.fetch(state)}")
  end
end
