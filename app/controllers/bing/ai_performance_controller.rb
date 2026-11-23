# encoding: UTF-8

module Bing
  # Uploaded rather than synced, since Bing offers AI Performance through no
  # API.
  class AiPerformanceController < ApplicationController
    TABS = {
      "days" => ["Days", "How often the blog was cited in Copilot and Bing's AI answers, day by day."],
      "pages" => ["Pages", "Which pages were cited, over the span their export covered."],
      "queries" => ["Grounding queries", "The phrases the AI searched with when it cited the blog, as a sample Bing takes."]
    }.freeze
    SEARCH_FIELDS = [Filtering::Contains.new(:q, field: :label, label: "Contains", placeholder: "e.g. /post/ or css")].freeze
    LIST_LAYOUT = "bing_ai_performance"
    QUERY_COLUMNS = %w[intent topic citation_share].freeze
    CITATIONS_COLOR = "#86198f"
    CITED_PAGES_COLOR = "#0e8aa6"
    # So the tab and span picked survive a search, a period or another page,
    # as a list's other states do.
    Kept = Struct.new(:query)

    def index
      @tab = params[:tab].presence_in(TABS.keys) || TABS.keys.first
      @layout = list_layout
      @tab == "days" ? load_days : load_citations
      @kept = Kept.new({tab: @tab, span: @span&.key}.compact)

      respond_to do |format|
        format.html
        format.csv do
          if @tab == "days"
            send_csv AiDay.to_csv(@days), filename: "bing-ai-days-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv"
          else
            send_csv AiCitation.to_csv(@scope, @tab), filename: "bing-ai-#{@tab}#{"-#{@span.key.tr(".", "-")}" if @span}.csv"
          end
        end
      end
    end

    # Read whole before anything is kept, so a wrong file changes nothing.
    def create
      file = params[:file]
      return redirect_to bing_ai_performance_path, alert: "Choose the file AI Performance's Export made, then upload it." unless file.respond_to?(:path)

      export = AiExport.new(file.path, file.original_filename)
      if export.daily?
        result = AiDay.sync(export.rows)
        redirect_to bing_ai_performance_path(tab: "days", from: export.from.iso8601, to: export.to.iso8601),
          notice: "Uploaded #{helpers.pluralize(export.rows.size, "day")} (#{l(export.from)} to #{l(export.to)}): #{result.summary}."
      else
        from, to = upload_span
        count = AiCitation.replace(export.kind, from, to, export.rows)
        span = AiCitation::Span.new(from, to)
        redirect_to bing_ai_performance_path(tab: export.kind, span: span.key),
          notice: "Uploaded #{helpers.pluralize(count, export.kind == "pages" ? "page" : "query")} for #{l(from)} to #{l(to)}, " \
            "replacing any earlier upload of that span."
      end
    rescue AiExport::Error => e
      redirect_to bing_ai_performance_path(tab: params[:tab]), alert: e.message
    end

    private

    # Pages and queries come as totals with no dates in them, so the span
    # they were exported over is given with the file.
    def upload_span
      from, to = %i[from to].map do |name|
        Date.iso8601(params[name].to_s)
      rescue Date::Error
        nil
      end
      raise AiExport::Error, "Give the dates this export covers, as picked in AI Performance before exporting it." unless from && to
      raise AiExport::Error, "The export's end date can't be before its start." if to < from
      raise AiExport::Error, "The export's end date can't be in the future." if to > Date.current

      [from, to]
    end

    def load_days
      @period = @layout.period(params)
      @days = @period.apply(AiDay.all).order(date: :desc).to_a
      @total_citations = @days.sum(&:citations)
      cited = @days.filter_map(&:cited_pages)
      @average_cited_pages = cited.sum.fdiv(cited.size) if cited.any?
      by_date = @days.index_by(&:date)
      @dates = (@period.from..@period.to).to_a
      @series = {citations: @dates.map { |date| by_date[date]&.citations }, cited_pages: @dates.map { |date| by_date[date]&.cited_pages }}
    end

    def load_citations
      @spans = AiCitation.ranges(@tab)
      @span = @spans.find { |span| span.key == params[:span] } || @spans.first
      @filtering = Filtering.new(params, fields: SEARCH_FIELDS)
      scope = @span ? AiCitation.where(kind: @tab, from: @span.from, to: @span.to) : AiCitation.none
      @total = scope.sum(:citations)
      @scope = @filtering.apply(scope).order(citations: :desc, label: :asc)
      @pagination = @layout.pagination(@scope, params)
      @citations = @pagination.records
    end
  end
end
