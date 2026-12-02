# encoding: UTF-8

module Mixpanel
  # A visitor is a device, as Mixpanel keeps one: a subscriber reading on
  # two devices is two visitors until the blog names them.
  class VisitorsController < BaseController
    # Visitors are put together from sessions in memory, so the list pages
    # an array the way Pagination pages a query.
    Paged = Struct.new(:rows) do
      def count = rows.size
      def skip(offset) = Paged.new(rows.drop(offset))
      def limit(size) = rows.first(size)
    end

    Visitor = Struct.new(:id, :sessions, :first_seen, :last_seen, :page_views, :engaged_seconds, :conversions, :country, :device, :user_id, keyword_init: true)

    def index
      @period = Period.new(params)
      sessions = Session.human.where(date: @period.from..@period.to).without(:pages, :event_counts).to_a
      visitors = sessions.group_by(&:visitor_id).map do |id, list|
        Visitor.new(id: id, sessions: list.size, first_seen: list.map(&:started_at).min, last_seen: list.map(&:started_at).max,
          page_views: list.sum(&:page_views), engaged_seconds: list.sum(&:engaged_seconds), conversions: list.flat_map(&:conversions).uniq,
          country: list.last.country, device: list.last.device, user_id: list.filter_map(&:user_id).last)
      end
      @sort = params[:sort].presence_in(%w[sessions page_views engaged_seconds last_seen]) || "last_seen"
      visitors = visitors.sort_by { |visitor| visitor.public_send(@sort) }.reverse
      @pagination = Pagination.new(Paged.new(visitors), params, default_per_page: 50)
      @visitors = @pagination.records
    end

    def show
      @sessions = Session.where(device_id: params[:id]).order(started_at: :desc).to_a
      raise ActionController::RoutingError, "No Mixpanel visitor #{params[:id]}" if @sessions.empty?

      @events = Event.where(:session_id.in => @sessions.map(&:id)).order(time: :asc).to_a.group_by(&:session_id)
    end
  end
end
