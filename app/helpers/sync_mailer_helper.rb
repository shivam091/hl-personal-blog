# encoding: UTF-8

module SyncMailerHelper
  def sync_digest_span(digest)
    "#{l(digest.from, format: :short)} to #{l(digest.to, format: :short)}"
  end

  def sync_digest_counts(digest)
    digest.counts.map { |status, count| "#{count} #{sync_status_label(status).downcase}" }.join(" · ")
  end
end
