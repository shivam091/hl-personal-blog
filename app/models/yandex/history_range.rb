# encoding: UTF-8

module Yandex
  # The days and pages picked on the older data page, checked before anything
  # spends the day's few requests.
  class HistoryRange
    include DateRangeForm

    attribute :pages, :string

    validate :days_must_be_exportable
    validate :pages_must_be_on_the_blog
    validate :must_fit_the_day

    def paths
      lines.map { |line| line.start_with?("/") ? line : path_on_the_blog(line) }.compact.uniq
    end

    def days
      from && to ? (from..to).to_a : []
    end

    def size
      paths.size * days.size
    end

    private

    def lines
      pages.to_s.split(/\s+/).compact_blank.uniq
    end

    def path_on_the_blog(url)
      uri = URI.parse(url)
      uri.path.presence || "/" if uri.is_a?(URI::HTTP) && uri.host == Blog.host
    rescue URI::InvalidURIError
      nil
    end

    def days_must_be_exportable
      newest = HistoryExport.newest_day
      if to && to > newest
        errors.add(:to, "must be #{I18n.l(newest)} or earlier; newer days come with the usual sync")
      end
      if from && from < Date.current - HistoryExport::REACH
        errors.add(:from, "can't be more than #{HistoryExport::REACH} days ago, as Yandex keeps no more")
      end
    end

    def pages_must_be_on_the_blog
      return errors.add(:pages, "can't be blank") if lines.empty?

      off = lines.reject do |line|
        line.start_with?("/") || path_on_the_blog(line)
      end
      errors.add(:pages, "must be on #{Blog.host}: #{off.first(3).join(", ")}") if off.any?
    end

    def must_fit_the_day
      return if size <= HistoryRequestService::FREE_A_DAY

      errors.add(:base, "#{paths.size} pages over #{days.size} days take #{size} requests, more than the #{HistoryRequestService::FREE_A_DAY} a day Yandex gives for free")
    end
  end
end
