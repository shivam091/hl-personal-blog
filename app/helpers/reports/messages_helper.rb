# encoding: UTF-8

module Reports
  module MessagesHelper
    # Green and orange from the chart palette, so verdicts read the same in
    # every chart; unmarked is the palette's neutral, as it isn't a verdict.
    VERDICT_SERIES = {
      "genuine" => ["Genuine", ChartsHelper::SHARE_COLORS[2]],
      "spam" => ["Spam", ChartsHelper::SHARE_COLORS[1]],
      "unmarked" => ["Not marked", ChartsHelper::SHARE_OTHER_COLOR]
    }.freeze

    FEEDBACK = {
      reported: ["Reported to Google", "check-circle", "text-emerald-600"],
      sending: ["Sending", "clock", "text-slate-400"],
      failed: ["Failed to send", "alert-triangle", "text-red-500"],
      unreportable: ["No assessment to report", "info", "text-slate-400"],
      unmarked: ["Not marked yet", "inbox", "text-slate-400"]
    }.freeze

    # Padded at the row's ends rather than per column, so a table lines up with the card's edge.
    MESSAGE_HEADING_CLASS = "px-3 py-2 font-medium first:pl-4 last:pr-4"
    MESSAGE_CELL_CLASS = "px-3 py-2 tabular-nums first:pl-4 last:pr-4"

    def message_cell_class = MESSAGE_CELL_CLASS

    # Bottom-aligned when wrapped, so a heading over two lines keeps its last line on the row.
    def message_th(label, wrap: false)
      tag.th(label, scope: "col", class: [MESSAGE_HEADING_CLASS, ("align-bottom" if wrap), "text-left"])
    end

    def message_td(content, tone = nil)
      tag.td(content, class: [MESSAGE_CELL_CLASS, tone])
    end

    def verdict_totals(by_verdict)
      by_verdict.values.transpose.map do |counts|
        counts.compact.sum if counts.any?
      end
    end

    def verdict_series(counts)
      VERDICT_SERIES.map do |verdict, (name, color)|
        ChartsHelper::Series.new(
          name: name,
          values: counts.fetch(verdict),
          color: color
        )
      end
    end

    def band_series(bands)
      verdict_series(
        "genuine" => bands.map(&:genuine),
        "spam" => bands.map(&:spam),
        "unmarked" => bands.map(&:unmarked)
      )
    end

    def share_or_dash(share)
      share ? number_to_percentage(share * 100, precision: 0) : "—"
    end

    def score_or_dash(score)
      score ? format("%.2f", score) : "—"
    end
  end
end
