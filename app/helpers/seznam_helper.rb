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

  # In the badges' hues, so a state reads the same in the list and the
  # charts.
  STATE_SWATCHES = {
    "indexed" => [ChartsHelper::SHARE_SWATCHES[2], ChartsHelper::SHARE_COLORS[2]],
    "crawled" => [ChartsHelper::SHARE_SWATCHES[3], ChartsHelper::SHARE_COLORS[3]],
    "redirect" => [ChartsHelper::SHARE_SWATCHES[0], ChartsHelper::SHARE_COLORS[0]],
    "error" => [ChartsHelper::SHARE_SWATCHES[1], ChartsHelper::SHARE_COLORS[1]],
    "unknown" => [ChartsHelper::SHARE_OTHER_SWATCH, ChartsHelper::SHARE_OTHER_COLOR]
  }.freeze

  def seznam_url_status_badge(status)
    tag.span(Seznam::UrlStatus::STATES.fetch(status.state), class: "#{BingHelper::BADGE_CLASS} #{URL_STATUS_BADGES.fetch(status.state)}")
  end

  def seznam_reindex_badge(request)
    tag.span(request.state_label, class: "#{BingHelper::BADGE_CLASS} #{REINDEX_BADGES.fetch(request.state)}")
  end

  STATES_CHART_LABEL = "Sitemap pages by how they stand with Seznam"

  def seznam_states_chart(states, label: STATES_CHART_LABEL)
    names = Seznam::UrlStatus::STATES
    ranking_chart(
      states.map do |state, count|
        [names.fetch(state), count, *STATE_SWATCHES.fetch(state)]
      end,
      total: states.values.sum,
      x_title: "Pages",
      y_title: "State",
      label: label,
      links: states.keys.to_h do |state|
        [names.fetch(state), seznam_url_statuses_path(state: state)]
      end
    )
  end

  def seznam_crawl_ages_chart(standing)
    ranking_chart(
      graded_rows(standing.crawl_ages),
      total: standing.total,
      x_title: "Pages",
      y_title: "Last crawled",
      label: "Pages by how long ago Seznam last crawled them"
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
