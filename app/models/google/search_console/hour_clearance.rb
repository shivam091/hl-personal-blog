# encoding: UTF-8

module Google
  module SearchConsole
    # Hours are kept until cleared by hand, since Search Console can't send
    # them again once it drops them.
    class HourClearance
      include DateRangeForm

      attribute :from, :date, default: -> {
        Date.current.prev_quarter.beginning_of_quarter
      }
      attribute :to, :date, default: -> {
        Date.current.prev_quarter.end_of_quarter
      }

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
    end
  end
end
