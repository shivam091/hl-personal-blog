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

  # Shaped like the other list states, so links keep the engine picked.
  Choice = Struct.new(:key) do
    def query
      google? ? {} : {engine: key}
    end

    def google?
      key == "google"
    end

    def label
      key.capitalize
    end

    def sync_kind
      SYNC_KINDS.fetch(key)
    end
  end

  private

  def load_engine
    @engine = Choice.new(params[:engine].presence_in(SYNC_KINDS.keys) || "google")
  end

  # Only Search Console splits its queries by country.
  def engine_summary(country: nil)
    case @engine.key
    when "bing" then Bing::Insights.new(@period)
    when "yandex" then Yandex::Insights.new(@period)
    else Google::SearchConsole::Summary.new(@period, country: country)
    end
  end
end
