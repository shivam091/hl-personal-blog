# encoding: UTF-8

module Mixpanel
  class EventsController < BaseController
    before_action :load_report

    # Enough of the latest to see what an event looks like without paging.
    LATEST = 50
    SEARCH_FIELDS = [Filtering::Contains.new(:q, field: :name, label: "Event contains", placeholder: "e.g. click or $mp_")].freeze
    SORT_COLUMNS = {"count" => "desc", "name" => "asc", "sessions" => "desc", "visitors" => "desc", "per_session" => "desc"}.freeze

    # The rows are an aggregate's hashes rather than a scope, so the search narrows them here, and the totals are over
    # the events it keeps, in each period by the same search.
    def index
      @filtering = Filtering.new(params, fields: SEARCH_FIELDS)
      @sorting = Sorting.new(params, columns: SORT_COLUMNS)
      @rows = sorted(searched(@report.event_names))
      @total = @report.event_totals(names_of(@rows))
      if (previous = @report.previous)
        @previous_rows = searched(previous.event_names)
        @previous_total = previous.event_totals(names_of(@previous_rows))
      end
      send_export if request.format.csv?
    end

    def show
      @name = params[:name]
      @latest = Event.human.where(name: @name, date: @period.from..@period.to).order(time: :desc).limit(LATEST).to_a
    end

    private

    def send_export
      send_csv Exports::Events.new(@rows, total: @total, previous_rows: @previous_rows, previous_total: @previous_total).to_csv("events"),
        filename: "mixpanel-events-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv", detail: "Mixpanel events, #{@period}"
    end

    def sorted(rows)
      @sorting.sort_rows(rows, tiebreak: ->(row) { row[:name].to_s }) do |row, column|
        column == "per_session" ? (row[:count].fdiv(row[:sessions]) if row[:sessions].positive?) : row[column.to_sym]
      end
    end

    def searched(rows)
      text = @filtering.values[:q]
      text ? rows.select { |row| row[:name].to_s.match?(/#{Regexp.escape(text)}/i) } : rows
    end

    # Every name when nothing is searched, so the total doesn't list them all in its query.
    def names_of(rows)
      rows.map { |row| row[:name] } if @filtering.searching?
    end
  end
end
