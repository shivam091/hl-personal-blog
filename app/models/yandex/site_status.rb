# encoding: UTF-8

module Yandex
  # Yandex refuses most reports until it has gathered a new site's data, so
  # a refusal then is something to wait out rather than a fault to look into.
  class SiteStatus
    include Mongoid::Document

    ID = "webmaster"
    READY = "OK"

    store_in client: :yandex, collection: "yandex_site_statuses"

    field :_id, type: String, default: ID, overwrite: true
    field :data_status, type: String
    field :checked_at, type: Time
    # A refusal after the data was once there is a fault, and shouldn't pass
    # for a new site's wait.
    field :ready_at, type: Time

    class << self
      def current
        where(_id: ID).first
      end

      # A sync shouldn't be lost to a check that only explains it.
      def check(client)
        site = current || new
        site.data_status = client.data_status
        site.checked_at = Time.current
        site.ready_at ||= site.checked_at if site.data_status == READY
        site.save!
        site
      rescue ApiClient::Error => e
        Rails.logger.warn("Couldn't check the site's status with Yandex: #{e.message}")
        site
      end
    end

    def waiting?
      data_status.present? && data_status != READY && ready_at.nil?
    end

    def excuses?(error)
      error.is_a?(ApiClient::NotReady) && waiting?
    end
  end
end
