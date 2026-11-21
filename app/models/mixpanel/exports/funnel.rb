# encoding: UTF-8

module Mixpanel
  module Exports
    # Shared by the tabs whose charts are funnels, so their CSVs read alike.
    module Funnel
      private

      def funnel(csv, label, unit, steps, before_steps = nil)
        first = steps.first
        csv << [label, unit, "Share of #{first ? first.first.downcase : "the first step"}", "Lost since step before"]
        steps.each_with_index do |(name, count), index|
          was = steps[index - 1].last if index.positive?
          # Plain where the chart shows no change, so a step isn't read as new against a period never compared.
          shown = before_steps ? cell(count, before_steps.dig(index, 1)) : count
          csv << [name, shown, (rate(count.fdiv(first.last)) if index.positive? && first.last.positive?),
            (was - count if was && count < was)]
        end
      end
    end
  end
end
