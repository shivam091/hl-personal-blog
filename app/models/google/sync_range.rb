# encoding: UTF-8

module Google
  # Any span of days, so a gap can be backfilled or days Google has revised
  # redone.
  class SyncRange
    include DateRangeForm

    DEFAULT_DAYS = 7

    attribute :from, :date, default: -> { Date.current - (DEFAULT_DAYS - 1) }
    attribute :to, :date, default: -> { Date.current }
    # Google keeps only so much history, and earlier days would come back
    # empty, looking like a sync that silently failed.
    attr_accessor :earliest

    validate :to_must_not_be_in_the_future
    validate :from_must_not_precede_earliest

    def days
      (to - from).to_i + 1
    end

    private

    def to_must_not_be_in_the_future
      errors.add(:to, "can't be in the future") if to && to > Date.current
    end

    def from_must_not_precede_earliest
      if from && earliest && from < earliest
        errors.add(:from, "can't be before #{I18n.l(earliest)}, the oldest day Google keeps")
      end
    end
  end
end
