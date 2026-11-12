# encoding: UTF-8

module Google
  module Recaptcha
    class ScoresController < ApplicationController
      # Requests are worked out from the score buckets, so only the date can
      # be sorted on in the database.
      LIST_LAYOUT = "recaptcha_scores"

      def index
        @layout = list_layout
        @period = @layout.period(params)
        @sorting = @layout.sorting(params, tiebreaker: :date)
        stats = @sorting.apply(@period.apply(Stat.all))

        respond_to do |format|
          format.html do
            @requests_by = ChartGranularity.new(
              params,
              period: @period,
              param: :requests_by
            )
            @challenges_by = ChartGranularity.new(
              params,
              period: @period,
              param: :challenges_by
            )
            @pagination = @layout.pagination(stats, params)
            @stats = @pagination.records
            period_stats = @period.apply(Stat.all).to_a
            @summary = summary(period_stats)
            # Only once a comparison is picked, and not with a period from
            # before the first sync, which would read as a jump from zero.
            if @period.compare? &&
              Stat.where(:date.lte => @period.previous.from).exists?
              previous_stats = @period.previous.apply(Stat.all).to_a
            end
            @previous_summary = summary(previous_stats) if previous_stats
            @report = Report.new(
              period_stats,
              period: @period,
              action: params[:recaptcha_action],
              previous: previous_stats
            )
          end
          format.csv do
            actions = params[:export] == "actions"
            send_csv actions ? Stat.actions_csv(stats) : Stat.to_csv(stats),
                     filename: "recaptcha-scores#{"-by-action" if actions}-#{@period.from.iso8601}-to-#{@period.to.iso8601}.csv",
                     detail: "#{actions ? "Scores by action" : "Daily scores"}, #{@period}"
          end
        end
      end

      # Google returns every day it still holds on each call, so there's no
      # range of days to choose.
      def sync
        SyncRequest.enqueue("recaptcha_metrics")
        redirect_to google_recaptcha_scores_path,
                    notice: "Syncing reCAPTCHA scores in the background. Refresh in a moment to see the latest days."
      end

      private

      # Added up in Ruby, since a period holds at most a few hundred days.
      def summary(stats)
        requests = stats.sum(&:requests)
        weighted = stats.sum { |stat| stat.average_score.to_f * stat.requests }
        GroupedScope::Row.new(
          "requests" => requests,
          "low_score_share" => (stats.sum(&:low_score_requests).fdiv(requests) if requests.positive?),
          "average_score" => (weighted / requests if requests.positive?),
          "failed_challenges" => stats.sum do |stat|
            stat.challenges["failed"].to_i
          end
        )
      end
    end
  end
end
