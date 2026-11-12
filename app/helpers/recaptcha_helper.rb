# encoding: UTF-8

module RecaptchaHelper
  def recaptcha_summary_metrics
    low_score = Google::Recaptcha::Stat::LOW_SCORE
    [
      DailyReport::Metric.new(
        field: :requests,
        label: "Requests",
        format: :count,
        icon: "activity",
        hint: "The number of requests reCAPTCHA scored, for every action on the site."
      ),
      DailyReport::Metric.new(
        field: :low_score_share,
        label: "Below #{low_score}",
        format: :percent,
        icon: "alert-triangle",
        lower_is_better: true,
        hint: "The share of requests scored below #{low_score}, the threshold Google suggests by default. " \
          "1.0 is very likely a good interaction, 0.0 is very likely a bot."
      ),
      DailyReport::Metric.new(
        field: :average_score,
        label: "Average score",
        format: :score,
        icon: "shield",
        hint: "The average score of the requests. 1.0 is very likely a good interaction, 0.0 is very likely a bot."
      ),
      DailyReport::Metric.new(
        field: :failed_challenges,
        label: "Failed challenges",
        format: :count,
        icon: "x",
        lower_is_better: true,
        hint: "Count of submitted challenge solutions that were incorrect or otherwise deemed suspicious, " \
          "so a subsequent challenge was triggered. Only checkbox keys show challenges."
      )
    ]
  end

  # So a row's change and colour can never disagree with its summary figure.
  def recaptcha_day_figures(stat)
    {
      requests: stat.requests,
      low_score_share: (stat.low_score_requests.fdiv(stat.requests) if stat.requests.positive?),
      average_score: stat.average_score,
      failed_challenges: (stat.challenges["failed"].to_i if stat.challenges.key?("failed"))
    }
  end

  def recaptcha_previous(granularity, values, size)
    return unless values

    days = (@period.previous.from..@period.previous.to).first(values.size)
    aligned(granularity.sums(days, values), size)
  end

  def recaptcha_action_counts(stat)
    stat.action_scores.transform_values do |buckets|
      buckets.sum { |bucket| bucket["count"] }
    end
  end
end
