# encoding: UTF-8

module Mixpanel
  # A visitor is a device, as Mixpanel keeps one: a subscriber reading on
  # two devices is two visitors until the blog names them.
  class VisitorsController < BaseController
    # Visitors are put together from sessions in memory, so the list narrows
    # and pages an array the way Filtering and Pagination do a query. Each
    # condition is matched as a case would match it, so a Contains field's
    # pattern and a Select's value both work unchanged.
    Rows = Struct.new(:rows) do
      def where(conditions) = Rows.new(rows.select do |row|
        conditions.all? { |field, value| value === row.public_send(field) }
      end)
      def from_country(country) = Rows.new(rows.select do |row|
        CountryCodes.covers?(country, row.country || CountryCodes::UNKNOWN)
      end)
      def count = rows.size
      def skip(offset) = Rows.new(rows.drop(offset))
      def limit(size) = rows.first(size)
    end

    Visitor = Struct.new(
      :id,
      :sessions,
      :first_seen,
      :last_seen,
      :page_views,
      :engaged_seconds,
      :conversions,
      :country,
      :device,
      :user_id,
      keyword_init: true
    ) do
      def subscriber = user_id.present?
      def goal = (conversions & Session::GOALS).any?
    end

    Total = Struct.new(
      :visitors,
      :sessions,
      :page_views,
      :engaged_seconds,
      keyword_init: true
    )

    LIST_LAYOUT = "mixpanel_visitors"
    DEVICES = %w[desktop mobile tablet].freeze

    def index
      @layout = list_layout
      @period = @layout.period(params)
      visitors = visitors_within(@period)
      @filtering = @layout.filtering(params, fields: search_fields(visitors))
      @sorting = @layout.sorting(params)
      matching = @filtering.apply(Rows.new(visitors)).rows
      @total = total(matching)
      # Nil before anything was stored for the period compared with, as on the reports, so a first period doesn't
      # read as every visitor new. Narrowed by the same search, so the total is set against its like.
      @previous_total = Report.new(@period).previous&.then do |report|
        total(@filtering.apply(Rows.new(visitors_within(report.period))).rows)
      end
      return send_export(sorted(matching)) if request.format.csv?

      @pagination = @layout.pagination(Rows.new(sorted(matching)), params)
      @visitors = @pagination.records
    end

    def show
      @sessions = Session.where(device_id: params[:id]).order(started_at: :desc).to_a
      raise ActionController::RoutingError, "No Mixpanel visitor #{params[:id]}" if @sessions.empty?

      @events = Event.where(:session_id.in => @sessions.map(&:id)).order(time: :asc).to_a.group_by(&:session_id)
    end

    private

    def send_export(visitors)
      send_csv Exports::Visitors.new(
        visitors,
        total: @total,
        previous_total: @previous_total
      ).to_csv("visitors"),
               filename: "mixpanel-visitors-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
               detail: "Mixpanel visitors, #{@period}"
    end

    def visitors_within(period)
      sessions = period.apply(Session.human).without(:pages).to_a
      sessions.group_by(&:visitor_id).map do |id, list|
        Visitor.new(
          id: id,
          sessions: list.size,
          first_seen: list.map(&:started_at).min,
          last_seen: list.map(&:started_at).max,
          page_views: list.sum(&:page_views),
          engaged_seconds: list.sum(&:engaged_seconds),
          conversions: list.flat_map(&:conversions).uniq,
          country: list.last.country,
          device: list.last.device,
          user_id: list.filter_map(&:user_id).last
        )
      end
    end

    # Countries are those of the period's visitors, so none is offered that would match nothing.
    def search_fields(visitors)
      countries = visitors.filter_map(&:country).uniq.sort.index_with do |code|
        helpers.country_label(code)
      end
      [
        Filtering::Contains.new(
          :q,
          field: :id,
          label: "Visitor id contains",
          placeholder: "e.g. 3f9a"
        ),
        Filtering::Country.new(
          :country,
          field: :country,
          label: "Country",
          choices: countries
        ),
        Filtering::Select.new(
          :device,
          field: :device,
          label: "Device",
          choices: DEVICES.index_with(&:humanize)
        ),
        Filtering::Condition.new(:subscriber, label: "Subscriber", conditions: {
          "yes" => ["Subscribers", {subscriber: true}],
          "no" => ["Not subscribers", {subscriber: false}]
        }),
        Filtering::Condition.new(:goal, label: "Reached a goal", conditions: {
          "yes" => ["Reached a goal", {goal: true}],
          "no" => ["Reached none", {goal: false}]
        })
      ]
    end

    # The id breaks ties, so equal figures keep their order from page to page.
    def sorted(visitors)
      visitors = visitors.sort_by do |visitor|
        [visitor.public_send(@sorting.column), visitor.id.to_s]
      end
      @sorting.direction == "desc" ? visitors.reverse : visitors
    end

    def total(visitors)
      Total.new(
        visitors: visitors.size,
        sessions: visitors.sum(&:sessions),
        page_views: visitors.sum(&:page_views),
        engaged_seconds: visitors.sum(&:engaged_seconds)
      )
    end
  end
end
