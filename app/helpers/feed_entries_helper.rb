# encoding: UTF-8

module FeedEntriesHelper
  FEED_ENTRY_CHIP_CLASS = "inline-flex rounded-full px-2 py-0.5 text-xs font-medium".freeze

  def entry_byline(entry)
    tag.span(
      "#{entry.type.capitalize} · #{l(entry.published_at.to_date)}",
      class: "text-xs text-slate-500"
    )
  end

  def feed_entry_rows(entry)
    [
      ["Type", feed_entry_chip(entry.type.capitalize, {type: entry.type}, "bg-slate-900 text-white hover:bg-slate-700")],
      ["Categories", feed_entry_chips(entry.category_names, :category, "bg-indigo-50 text-indigo-700 hover:bg-indigo-100")],
      ["Tags", feed_entry_chips(entry.tag_names, :tag, "bg-slate-100 text-slate-700 hover:bg-slate-200")],
      ["Published", (time_tag(entry.published_at, l(entry.published_at)) if entry.published_at)],
      ["Updated", (time_tag(entry.last_modified_at, l(entry.last_modified_at)) if entry.last_modified_at)]
    ]
  end

  # Sends from before each recipient was recorded have no count if a restart
  # cut them short, and nothing says who they reached.
  def notification_summary(entry)
    if entry.notifying?
      return "Sending to subscribers since #{l(entry.notified_at)}"
    end
    unless entry.notified_count
      return "Sending was cut short on #{l(entry.notified_at)}"
    end

    sent = "Sent to #{pluralize(entry.notified_count, "subscriber")}"
    sent += ", #{entry.notification_failures.size} undelivered" if entry.notification_failures.present?
    "#{sent} on #{l(entry.notified_at)}"
  end

  def notification_color(entry)
    return "text-slate-500" if entry.notifying?

    if entry.notified_count.nil? || entry.notification_failures.present?
      "text-amber-600"
    else
      "text-emerald-600"
    end
  end

  def notified_entries_chart(entries)
    stacked_chart(
      entries.map { |entry| entry.notified_at.to_date },
      [
        ChartsHelper::Series.new(
          name: "Delivered",
          values: entries.map(&:notified_count),
          color: ChartsHelper::SHARE_COLORS[0]
        ),
        ChartsHelper::Series.new(
          name: "Undelivered",
          values: entries.map { |entry| entry.notification_failures.size },
          color: ChartsHelper::SHARE_COLORS[1]
        )
      ],
      titles: entries.map(&:name),
      x_title: "Sent",
      y_title: "Emails",
      label: "Subscriber emails delivered and undelivered for each entry sent"
    )
  end

  private

  def feed_entry_chips(names, filter, colors)
    safe_join(
      names.map { |name| feed_entry_chip(name, {filter => name}, colors) },
      " "
    ).presence
  end

  def feed_entry_chip(text, filters, colors)
    link_to text, feed_entries_path(filters), class: "#{FEED_ENTRY_CHIP_CLASS} #{colors}"
  end
end
