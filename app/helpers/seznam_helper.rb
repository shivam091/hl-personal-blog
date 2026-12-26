# encoding: UTF-8

module SeznamHelper
  URL_STATUS_BADGES = {
    "indexed" => "bg-emerald-100 text-emerald-800",
    "crawled" => "bg-amber-100 text-amber-800",
    "redirect" => "bg-amber-100 text-amber-800",
    "error" => "bg-red-100 text-red-800",
    "unknown" => "bg-slate-100 text-slate-700"
  }.freeze

  REINDEX_BADGES = {
    "sent" => "bg-sky-100 text-sky-800",
    "crawled" => "bg-emerald-100 text-emerald-800",
    "refused" => "bg-red-100 text-red-800"
  }.freeze

  def seznam_url_status_badge(status)
    tag.span(Seznam::UrlStatus::STATES.fetch(status.state), class: "#{BingHelper::BADGE_CLASS} #{URL_STATUS_BADGES.fetch(status.state)}")
  end

  def seznam_reindex_badge(request)
    tag.span(request.state_label, class: "#{BingHelper::BADGE_CLASS} #{REINDEX_BADGES.fetch(request.state)}")
  end

  def seznam_states_chart(states)
    names = Seznam::UrlStatus::STATES
    ranking_chart(
      kind_rows(states.map do |state, count|
        [names.fetch(state), count]
      end),
      total: states.values.sum,
      x_title: "Pages",
      y_title: "State",
      label: "Sitemap pages by how they stand with Seznam",
      links: states.keys.to_h do |state|
        [names.fetch(state), seznam_url_statuses_path(state: state)]
      end
    )
  end

  # A sync can bring some figures without the others, so the last day alone
  # could leave a tile empty.
  def seznam_index_tiles(days)
    seznam_index_colors.map do |field, color|
      day = days.reverse_each.find { |candidate| candidate[field] }
      [Seznam::IndexDay::LABELS.fetch(field.to_s), day&.[](field), color, day ? "On #{l(day.date)}" : "No figure yet"]
    end
  end

  # Both count pages as they stood, so a longer bucket shows its latest day.
  def seznam_index_measures(days, granularity)
    dates = days.map(&:date)
    counted = {
      whole: true,
      tick: ->(value) { axis_value(value, :count) },
      reading: ->(value) { metric_value(value, :count) }
    }
    seznam_index_colors.slice(:indexed, :downloaded).map do |field, color|
      ChartsHelper::Measure.new(
        name: Seznam::IndexDay::LABELS.fetch(field.to_s),
        values: granularity.latest(dates, days.map(&field)),
        color: color,
        dashed: field == :downloaded,
        **counted
      )
    end.select { |measure| measure.values.any? }
  end

  private

  def seznam_index_colors
    colors = Seznam::IndexingController
    {
      indexed: colors::INDEXED_COLOR,
      downloaded: colors::DOWNLOADED_COLOR,
      redirected: colors::REDIRECTED_COLOR,
      failed: colors::FAILED_COLOR
    }
  end
end
