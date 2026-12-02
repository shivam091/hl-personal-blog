# encoding: UTF-8

module Mixpanel
  class SessionsController < BaseController
    FILTERS = %i[source country device landing page converted goal issues returning bots].freeze

    def index
      @period = Period.new(params)
      @filters = params.permit(*FILTERS).to_h.symbolize_keys.compact_blank
      @pagination = Pagination.new(filtered, params, default_per_page: 25)
      @sessions = @pagination.records.to_a
      # A page's events at once rather than per row, for the inner tables.
      @events = Event.where(:session_id.in => @sessions.map(&:id)).order(time: :asc).to_a.group_by(&:session_id)
      @choices = {
        source: Session.where(date: @period.from..@period.to).distinct(:source).compact.sort,
        country: Session.where(date: @period.from..@period.to).distinct(:country).compact.sort,
        device: %w[desktop mobile tablet]
      }
    end

    def show
      @session = Session.find(params[:id])
      @events = @session.events.to_a
      @visitor_sessions = Session.where(device_id: @session.device_id).order(started_at: :desc).limit(20).to_a if @session.device_id
    rescue Mongoid::Errors::DocumentNotFound
      raise ActionController::RoutingError, "No Mixpanel session #{params[:id]}"
    end

    private

    def filtered
      scope = Session.where(date: @period.from..@period.to)
      scope = scope.where(bot: false) unless @filters[:bots] == "1"
      scope = scope.where(source: @filters[:source]) if @filters[:source]
      scope = scope.where(country: @filters[:country]) if @filters[:country]
      scope = scope.where(device: @filters[:device]) if @filters[:device]
      scope = scope.where(landing_path: @filters[:landing]) if @filters[:landing]
      scope = scope.where("pages.path" => @filters[:page]) if @filters[:page]
      # A first element rather than "not empty", since a session with none doesn't store the field.
      scope = scope.where("conversions.0" => {"$exists" => true}) if @filters[:converted] == "1"
      scope = scope.where(conversions: @filters[:goal]) if @filters[:goal]
      scope = scope.any_of({:rage_clicks.gt => 0}, {:dead_clicks.gt => 0}, {:js_errors.gt => 0}) if @filters[:issues] == "1"
      scope = scope.where(:number.gt => 1) if @filters[:returning] == "1"
      scope.order(started_at: :desc, _id: :desc)
    end
  end
end
