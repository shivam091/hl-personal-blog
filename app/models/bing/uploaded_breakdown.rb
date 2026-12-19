# encoding: UTF-8

module Bing
  # Takes no period, since the file's totals are for whatever range was picked
  # in Bing. Shown beside dated figures, they need the upload's day named.
  class UploadedBreakdown
    def initialize(kind)
      @kind = kind
    end

    def any?
      upload.present?
    end

    def day
      upload.day
    end

    def figures
      @figures ||= Stat.grouped(BreakdownTotal.of(upload), by: [:label]).index_by do |row|
        row[:label]
      end
    end

    def clicks(label)
      figures[label]&.clicks.to_i
    end

    def impressions(label)
      figures[label]&.impressions.to_i
    end

    private

    def upload
      return @upload if defined?(@upload)

      @upload = BreakdownTotal.latest_upload(@kind)
    end
  end
end
