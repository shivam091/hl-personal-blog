# encoding: UTF-8

module Google
  module SearchConsole
    # Hours are kept until cleared by hand, since Search Console can't send
    # them again once it drops them. A form object so the date range is
    # validated like any model.
    class HourClearance
      include ActiveModel::Model
      include ActiveModel::Attributes

      attribute :from, :date, default: -> { Date.current.prev_quarter.beginning_of_quarter }
      attribute :to, :date, default: -> { Date.current.prev_quarter.end_of_quarter }

      validate :dates_must_be_valid
      validate :to_must_not_precede_from

      # By the Pacific day an hour belongs to, the one hours are listed
      # under, so a day is cleared whole and never keeps only some of its
      # hours.
      def scope
        HourStat.where(:date.gte => from, :date.lte => to)
      end

      # Rows can't be deleted through the view, so the days' buckets go.
      def clear
        HourStat::Bucket.where(:date.gte => from, :date.lte => to).delete_all
      end

      private

      # A date that doesn't parse becomes nil, which would otherwise read as
      # "left blank" when it was actually mistyped.
      def dates_must_be_valid
        %i[from to].each do |name|
          next if public_send(name)

          errors.add(name, raw(name).present? ? "is not a valid date" : :blank)
        end
      end

      def to_must_not_precede_from
        errors.add(:to, "can't be before the start date") if from && to && to < from
      end

      def raw(name)
        @attributes[name.to_s].value_before_type_cast
      end
    end
  end
end
