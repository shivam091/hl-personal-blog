# encoding: UTF-8

module ApplicationHelper
  # Lets each list control change its own params without wiping out the
  # state the other controls put in the URL.
  def list_url(*states, **overrides)
    url_for(states.compact.map(&:query).reduce({}, :merge).merge(overrides).compact)
  end

  # In a new tab, so the report here stays open to read against it.
  def open_in_button(label, url)
    return unless url

    link_to url, target: "_blank", rel: "noopener", class: outline_button_class do
      safe_join([label, icon("external-link", size: 14)])
    end
  end

  # The first keeps the plain name, so it can still be linked to and found by it.
  def unique_dom_id(name)
    @dom_ids ||= Hash.new(0)
    repeat = @dom_ids[name] += 1
    repeat > 1 ? "#{name}-#{repeat}" : name
  end

  # URLs the frontend stores aren't validated here, and a javascript: one
  # would run in the signed-in session when clicked.
  def http_url(url)
    uri = URI.parse(url.to_s)
    url if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  # The button must come before every option, the blank one included, for
  # browsers that style the open list to show the choice through it; the
  # rest drop it and draw a plain select.
  def picker_select_tag(name, option_tags, include_blank: nil, **options)
    option_tags = options_for_select([[include_blank, ""]]) + option_tags if include_blank
    select_tag(name, tag.button(tag.selectedcontent) + option_tags, **options)
  end

  EXTERNAL_LINK_CLASS = "-m-1.5 shrink-0 rounded p-1.5 text-slate-500 hover:text-slate-900"

  # Same address as the links in the blog's emails, so both reach the same page.
  def blog_live_url(path_or_url)
    value = path_or_url.to_s
    return http_url(value) if value.match?(%r{\Ahttps?://}i)

    origin = Blog.url
    "#{origin}#{value}" if origin.present? && value.start_with?("/")
  end

  # Truncation is opt-in so a row that must keep its figures in view can
  # shorten the name while a table column otherwise fits its data.
  def blog_page_link(text, path, live: text, title: live, truncate: false)
    live_url = blog_live_url(live)
    text_class = "#{truncate ? "truncate" : "whitespace-nowrap"} min-w-6 font-medium text-slate-900 hover:underline"
    tag.span(class: ["flex items-center gap-1.5", truncate && "max-w-full min-w-0"]) do
      parts = [
        path ? link_to(text, path, class: text_class, title: title) : tag.span(text, class: text_class.sub(" hover:underline", ""), title: title)
      ]
      if live_url
        parts << external_link(live_url, label: "Open #{text} on the blog")
      end
      safe_join(parts)
    end
  end

  # Compact writes the year once when both ends share it, so a phone fits a
  # period and its comparison on one line. Without year it leaves it out
  # altogether, for dates read beside a period that already gives it.
  def period_dates(period, compact: false, year: true)
    label = lambda do |date, year: true|
      l(date, format: compact ? (year ? :compact : :day_month) : :default)
    end
    if period.from == period.to
      return time_tag(period.from, label.(period.from, year: year))
    end

    safe_join([
      time_tag(period.from, label.(period.from, year: period.from.year != period.to.year)),
      tag.span(" – ", aria: {hidden: "true"}),
      tag.span(" to ", class: "sr-only"),
      time_tag(period.to, label.(period.to, year: year))
    ])
  end

  # Icon-only, so it sits beside a link without competing with it.
  def external_link(url, label:)
    link_to(
      icon("external-link", size: 12),
      url,
      target: "_blank",
      rel: "noopener",
      title: "Open in a new tab",
      class: EXTERNAL_LINK_CLASS,
      aria: {label: label}
    )
  end

  # pluralize inflects only the noun, and the verb after it has to agree too.
  def is_or_are(count)
    count == 1 ? "is" : "are"
  end

  # Nested values stay readable instead of showing Ruby's inspect format.
  def log_value(value)
    case value
    when Hash, Array
      tag.pre(JSON.pretty_generate(value), class: "whitespace-pre-wrap break-all font-mono text-xs")
    when nil, ""
      tag.span("—", class: "text-slate-500")
    else
      value.to_s
    end
  end

  def yes_no(value)
    value ? "Yes" : "No"
  end
end
