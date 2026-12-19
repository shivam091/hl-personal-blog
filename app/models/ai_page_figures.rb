# encoding: UTF-8

# A column a figure rather than one shared by every engine, as they don't count
# the same thing: Google gives impressions and clicks, Bing citations, and Yandex
# nothing. Each is a total over its latest upload's own range, so none follows a
# period or can be compared with one before.
class AiPageFigures
  Column = Struct.new(
    :key,
    :engine,
    :label,
    :note,
    :csv_heading,
    :figures,
    keyword_init: true
  ) do
    # None while the figure itself is unknown, which isn't the same as no page
    # having any.
    def total(paths)
      figures && Array(paths).sum { |path| figures.fetch(path, 0) }
    end
  end

  def initialize(google: nil, bing: nil)
    @google = google if google&.covered
    @bing = bing if bing&.pages_uploaded_at
  end

  # An engine with nothing uploaded has no column, as it would be empty all the
  # way down.
  def columns
    @columns ||= [*google_columns, *bing_columns]
  end

  def any?
    columns.any?
  end

  def csv_headings
    columns.map(&:csv_heading)
  end

  def totals(paths)
    columns.map { |column| column.total(paths) }
  end

  private

  def google_columns
    return [] unless @google

    covered = @google.covered
    note = "Google's total for #{I18n.l(covered.begin)} – #{I18n.l(covered.end)}, from the latest Generative AI upload, whatever period is picked"
    labels = Google::SearchConsole::GenerativeAiSummary::HEADINGS
    [
      [:google_ai_impressions, @google.pages],
      [:google_ai_clicks, @google.page_clicks]
    ].zip(labels, @google.csv_headings).map do |(key, figures), label, csv_heading|
      Column.new(
        key: key,
        engine: Google::SearchConsole::Summary::NAME,
        label: label,
        note: note,
        csv_heading: csv_heading,
        figures: figures
      )
    end
  end

  def bing_columns
    return [] unless @bing

    uploaded = @bing.pages_uploaded_at.to_date
    [
      Column.new(
        key: :bing_ai_citations,
        engine: Bing::Insights::NAME,
        label: "Bing AI citations",
        note: "Times Copilot and Bing's AI answers cited the page, from the export uploaded on #{I18n.l(uploaded)}, over the range it was exported for",
        csv_heading: "Bing AI citations uploaded #{uploaded.iso8601}",
        figures: @bing.citations_by_page
      )
    ]
  end
end
