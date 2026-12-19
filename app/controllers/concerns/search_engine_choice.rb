# encoding: UTF-8

# One engine at a time, since each ranks the blog its own way and a query's
# position on one says nothing of another's.
module SearchEngineChoice
  extend ActiveSupport::Concern

  SYNC_KINDS = {
    "google" => "search_console_performance",
    "bing" => "bing_performance",
    "yandex" => "yandex_performance"
  }.freeze
  ALL = "all"

  # Shaped like the other list states, so links keep the engine picked.
  Choice = Struct.new(:key) do
    def query
      google? ? {} : {engine: key}
    end

    def google?
      key == "google"
    end

    def all?
      key == ALL
    end

    def label
      all? ? "All engines" : key.capitalize
    end

    # Nil for all of them, as each syncs on its own.
    def sync_kind
      SYNC_KINDS[key]
    end
  end

  private

  # All together only where a report can add them up.
  def load_engine(all: false)
    @engine = Choice.new(params[:engine].presence_in([*SYNC_KINDS.keys, *(ALL if all)]) || "google")
  end

  # Only Search Console splits its queries by country.
  def engine_summary(country: nil)
    case @engine.key
    when "bing" then Bing::Insights.new(@period)
    when "yandex" then Yandex::Insights.new(@period)
    when ALL then AllEnginesSearch.new(@period, engines: engine_summaries)
    else Google::SearchConsole::Summary.new(@period, country: country)
    end
  end

  def engine_summaries
    [Google::SearchConsole::Summary, Bing::Insights, Yandex::Insights].map do |summary|
      summary.new(@period)
    end
  end
end
