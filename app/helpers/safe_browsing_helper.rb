# encoding: UTF-8

module SafeBrowsingHelper
  # Named by Google's threat types, so a flagged link says what it was flagged for.
  def link_check_badge(check)
    label, classes = if check.flagged?
      [check.threat_labels.join(", "), "bg-red-100 text-red-800"]
    else
      ["Safe", "bg-emerald-100 text-emerald-800"]
    end

    tag.span(label, class: ["rounded-full px-2 py-0.5 text-xs font-medium", classes])
  end

  def flagged_links_summary(count)
    "#{pluralize(count, "link")} readers clicked #{is_or_are(count)} listed by Google as unsafe."
  end
end
