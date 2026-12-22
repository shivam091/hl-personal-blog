# encoding: UTF-8

module Reports
  module ContentScorecardsHelper
    ACCEPTANCE_HINT = "Accepted as a share of answers to the consent banner, once there are " \
      "#{CountryBanners::MIN_ANSWERS_FOR_RATE}+. Only readers in the EEA, UK and Switzerland, or of " \
      "unknown country, are asked. Every country."

    # The figure the list is ordered by, so the meter column follows the order picked.
    def scorecard_figure(row, potential)
      potential ? row&.potential : row&.score
    end

    def scorecard_rank_class(rank)
      case
      when rank.nil?
        "text-slate-500"
      when rank >= 0.75
        "text-emerald-700"
      when rank < 0.25
        "text-amber-700"
      else
        "text-slate-700"
      end
    end

    def scorecard_rank_title(rank)
      "Ahead of #{number_to_percentage(rank * 100, precision: 0)} of entries" if rank
    end

    def scorecard_value(measure, value)
      if value.nil?
        "—"
      elsif measure.key == :performance
        (value * 100).round
      else
        metric_value(value, measure.format)
      end
    end

    # Speed is Lighthouse's latest score, not the period's, so there's no
    # earlier one to compare.
    def scorecard_value_change(measure, value, before)
      return if measure.key == :performance || value.nil? || before.nil?

      row_change(value, before, CompareHelper::Measure.new(false, measure.format))
    end

    def ai_upload_dates(covered)
      "#{l(covered.begin)} – #{l(covered.end)}"
    end

    def ai_impressions_title(covered)
      "Google's total for #{ai_upload_dates(covered)}, from the latest Generative AI upload; " \
        "shown, not ranked"
    end
  end
end
