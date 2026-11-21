# encoding: UTF-8

module Mixpanel
  class EventsController < BaseController
    before_action :load_report

    # Enough of the latest to see what an event looks like without paging.
    LATEST = 50
    SEARCH_FIELDS = [
      Filtering::Contains.new(
        :q,
        field: :name,
        label: "Event contains",
        placeholder: "e.g. click or $mp_"
      )
    ].freeze
    LIST_LAYOUT = "mixpanel_events"

    # The rows are an aggregate's hashes rather than a scope, so the search narrows them here, and the totals are over
    # the events it keeps, in each period by the same search.
    def index
      @filtering = @layout.filtering(params, fields: SEARCH_FIELDS)
      @sorting = @layout.sorting(params)
      @rows = sorted(searched(@report.event_names))
      @total = @report.event_totals(names_of(@rows))
      if (previous = @report.previous)
        @previous_rows = searched(previous.event_names)
        @previous_total = previous.event_totals(names_of(@previous_rows))
      end
      return send_export if request.format.csv?

      @pagination = @layout.pagination(LoadedRows.new(@rows), params)
    end

    def show
      @name = params[:name]
      @granularity = ChartGranularity.new(
        params,
        period: @period,
        since: ChartGranularity::NEW_SOURCES_SINCE
      )
      @latest = @period.apply(Event.human.where(name: @name)).order(time: :desc).limit(LATEST).to_a
      @properties = @report.event_properties(@name)
      @previous_properties = @report.previous&.event_properties(@name)
      # The first when it's one this period doesn't have, so a link still opens after another period is picked.
      varying = @properties.varying
      @property = varying.find { |property| property.key == params[:property] } ||
                    varying.first
    end

    private

    def send_export
      send_csv Exports::Events.new(
        @rows,
        total: @total,
        previous_rows: @previous_rows,
        previous_total: @previous_total
      ).to_csv("events"),
               filename: "mixpanel-events-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
               detail: "Mixpanel events, #{@period}"
    end

    def sorted(rows)
      @sorting.sort_rows(rows, tiebreak: ->(row) { row[:name].to_s }) do |row, column|
        if column == "per_session"
          (row[:count].fdiv(row[:sessions]) if row[:sessions].positive?)
        else
          row[column.to_sym]
        end
      end
    end

    def searched(rows)
      text = @filtering.values[:q]
      if text
        rows.select { |row| row[:name].to_s.match?(/#{Regexp.escape(text)}/i) }
      else
        rows
      end
    end

    # Every name when nothing is searched, so the total doesn't list them all in its query.
    def names_of(rows)
      rows.map { |row| row[:name] } if @filtering.searching?
    end
  end
end
