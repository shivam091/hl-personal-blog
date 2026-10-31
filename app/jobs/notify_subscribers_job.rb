# encoding: UTF-8

class NotifySubscribersJob < ApplicationJob
  queue_as :default

  def perform(url, claim)
    entry = FeedEntry.where(_id: url).first
    return unless entry

    sent = entry.notify_subscribers(claim)
    Rails.logger.info("Notified #{sent} subscribers about #{url}")
  end
end
