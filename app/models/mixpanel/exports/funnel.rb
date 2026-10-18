# encoding: UTF-8

module Mixpanel
  module Exports
    # A funnel chart's steps as the chart reads them: each step's count, its share of the first step and what was lost
    # since the step before, for the tabs whose charts are funnels.
    module Funnel
      private

      # steps and before_steps are [name, count] pairs; before_steps the same steps from the period compared with.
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
