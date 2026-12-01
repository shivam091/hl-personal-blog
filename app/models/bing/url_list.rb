# encoding: UTF-8

module Bing
  # The URLs typed or pasted to submit, one a line, checked before anything
  # spends the quota, so a typo doesn't use up one of the day's few.
  class UrlList
    include ActiveModel::Model
    include ActiveModel::Attributes

    attribute :urls, :string

    validate :urls_must_be_given
    validate :urls_must_be_on_the_blog
    validate :urls_must_fit_a_batch

    class << self
      def human_attribute_name(attribute, options = {})
        attribute.to_s == "urls" ? "URLs" : super
      end
    end

    def list
      urls.to_s.split(/[\s,]+/).map(&:strip).compact_blank.uniq
    end

    private

    def urls_must_be_given
      errors.add(:urls, "can't be blank") if list.empty?
    end

    # The engines take only URLs on the site they were asked about.
    def urls_must_be_on_the_blog
      host = Blog.host
      off = list.reject do |url|
        uri = URI.parse(url)
        uri.is_a?(URI::HTTP) && uri.host == host
      rescue URI::InvalidURIError
        false
      end
      errors.add(:urls, "must be on #{host}: #{off.first(3).join(", ")}#{" and #{off.size - 3} more" if off.size > 3}") if off.any?
    end

    def urls_must_fit_a_batch
      errors.add(:urls, "can't be more than #{limit} at once") if list.size > limit
    end

    def limit
      UrlSubmitService::BATCH_SIZE
    end
  end
end
