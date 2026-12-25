# encoding: UTF-8

class SyncAfterDeployJob < ApplicationJob
  queue_as :default

  # A new version takes a moment to reach every Cloudflare location, and a
  # sync that reads the old one would find nothing new.
  WAIT = 30.seconds
  # The sitemap first, as inspecting the feed's new entries looks for their
  # pages in it.
  KINDS = %w[sitemap feed].freeze

  class << self
    # Recorded before the wait, so a sync lost to a restart still shows as
    # stalled.
    def request
      # The deploy asks again when an answer is slow, and two syncs at once
      # could each add the same new entry.
      return if SyncRequest.where(trigger: "deploy", status: "queued", :created_at.gt => WAIT.ago).exists?

      ids = KINDS.to_h { |kind| [kind, SyncRequest.create!(kind: kind, trigger: "deploy").id.to_s] }
      set(wait: WAIT).perform_later(ids)
    end
  end

  def perform(ids)
    SyncSitemapJob.perform_now(request_id: ids["sitemap"])
  ensure
    # The feed doesn't depend on the sitemap, so a failure there shouldn't cost it.
    SyncFeedJob.perform_now(request_id: ids["feed"])
  end
end
