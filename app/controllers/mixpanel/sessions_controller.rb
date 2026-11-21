# encoding: UTF-8

module Mixpanel
  class SessionsController < BaseController
    # A page or landing linked from another table must match only itself, or
    # /post/a would bring /post/ab along and the list wouldn't add up to the
    # figure the link was on.
    class Exact < Filtering::Contains
      def apply(scope, values)
        values[name] ? scope.where(field => values[name]) : scope
      end
    end

    # Bots and likely bots are left out unless asked for, so it narrows when nothing is picked.
    class Bots < Filtering::Select
      def apply(scope, values)
        case values[name]
        when nil then scope.where(bot: false, bot_sign: nil)
        when "likely" then scope.where(bot: false, :bot_sign.ne => nil)
        else scope
        end
      end
    end

    # Each tab is a condition over several fields rather than one field's value.
    class ConditionTabs < Filtering::Tabs
      def apply(scope, key)
        key ? scope.where(choices.fetch(key).last) : scope
      end
    end

    TABS = ConditionTabs.new(
      :show,
      field: nil,
      label: "Filter sessions",
      choices: {
        "converted" => ["Reached a goal", {:conversions.in => Session::GOALS}],
        "issues" => ["Had trouble", {"$or" => [{:rage_clicks.gt => 0}, {:dead_clicks.gt => 0}, {:js_errors.gt => 0}]}],
        "returning" => ["Returning", {:number.gt => 1}]
      }
    )
    # Other pages still link with the checkboxes the list once had.
    LEGACY_TABS = %w[converted issues returning].freeze
    Totals = Struct.new(
      :sessions,
      :visitors,
      :page_views,
      :engaged_seconds,
      :duration_seconds,
      :goals,
      keyword_init: true
    ) do
      def seconds_per_session = (engaged_seconds.fdiv(sessions) if sessions.positive?)
      def duration_per_session = (duration_seconds.fdiv(sessions) if sessions.positive?)
    end

    LIST_LAYOUT = "mixpanel_sessions"

    def index
      @layout = list_layout
      @period = @layout.period(params)
      @filtering = @layout.filtering(search_params, fields: search_fields)
      @sorting = @layout.sorting(params)
      sessions = @sorting.apply(@filtering.apply(in_period(@period)))
      # Over every matching session rather than the page shown, so the total
      # holds however the list is paged.
      @totals = totals(sessions)
      # Only once anything was stored then, or every visit would read as new.
      previous = Report.new(@period).previous
      @previous_totals = totals(@filtering.apply(in_period(previous.period))) if previous
      return send_export(sessions) if request.format.csv?

      @pagination = @layout.pagination(sessions, params)
      @sessions = @pagination.records.to_a
      @tab_counts = @filtering.tab_counts(in_period(@period))
      # A page's events at once rather than per row, for the inner tables.
      @events = Event.where(:session_id.in => @sessions.map(&:id)).order(time: :asc).to_a.group_by(&:session_id)
    end

    def show
      @session = Session.find(params[:id])
      @events = @session.events.to_a
      @visitor_sessions = Session.where(device_id: @session.device_id).order(started_at: :desc).limit(20).to_a if @session.device_id
    rescue Mongoid::Errors::DocumentNotFound
      raise ActionController::RoutingError, "No Mixpanel session #{params[:id]}"
    end

    private

    # Pages are left behind, as they're the bulk of a session and no column reads them.
    def send_export(sessions)
      send_csv Exports::Sessions.new(
        sessions.without(:pages),
        total: @totals,
        previous_total: @previous_totals
      ).to_csv("sessions"),
               filename: "mixpanel-sessions-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
               detail: "Mixpanel sessions, #{@period}"
    end

    def in_period(period)
      period.apply(Session)
    end

    # Page is also the list's page number, so a visited page is its own param;
    # links still sending it as page carry a path, which a number never is.
    def search_params
      legacy = LEGACY_TABS.find { |key| params[key] == "1" }
      merged = if params[:show].blank? && legacy
        params.merge(show: legacy)
      else
        params
      end
      if params[:visited].blank? && params[:page].to_s.start_with?("/")
        merged.merge(visited: params[:page])
      else
        merged
      end
    end

    # A value linked from another period's table is kept as a choice, so the
    # filter isn't dropped for not being among this period's.
    def search_fields
      period = in_period(@period)
      sources = (period.distinct(:source).compact | [params[:source].presence].compact).sort
      named = [params[:country], params[Filtering::CountryExclusion::PARAM]]
                .grep(String)
      countries = (period.distinct(:country) | named).compact_blank.sort
      [
        Filtering::Select.new(
          :source,
          field: :source,
          label: "Source",
          choices: sources
        ),
        Filtering::Country.new(
          :country,
          field: :country,
          label: "Country",
          choices: countries.index_with { |code| helpers.country_label(code) }
        ),
        Filtering::Select.new(
          :device,
          field: :device,
          label: "Device",
          choices: %w[desktop mobile tablet].index_with(&:humanize)
        ),
        Filtering::Select.new(
          :goal,
          field: :conversions,
          label: "Did",
          blank_label: "Anything",
          choices: Session::CONVERSIONS.transform_values(&:first)
        ),
        Bots.new(
          :bots,
          field: :bot,
          label: "Bots",
          choices: {"1" => "Included", "likely" => "Likely bots only"},
          blank_label: "Left out"
        ),
        Exact.new(
          :visited,
          field: "pages.path",
          label: "Visited page",
          placeholder: "/post/…"
        ),
        Exact.new(
          :landing,
          field: :landing_path,
          label: "Landed on",
          placeholder: "/post/…"
        )
      ]
    end

    def totals(scope)
      rows = scope.pluck(:device_id, :distinct_id, :page_views, :engaged_seconds, :duration_seconds, :conversions)
      Totals.new(
        sessions: rows.size,
        visitors: rows.map { |device, distinct| device || distinct }.uniq.size,
        page_views: rows.sum { |row| row[2].to_i },
        engaged_seconds: rows.sum { |row| row[3].to_i },
        duration_seconds: rows.sum { |row| row[4].to_i },
        goals: rows.count { |row| Array(row[5]).intersect?(Session::GOALS) }
      )
    end
  end
end
