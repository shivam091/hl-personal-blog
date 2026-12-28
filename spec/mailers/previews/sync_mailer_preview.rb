# encoding: UTF-8

# From the development database's own syncs and snapshots, so the mail is seen
# with real figures.
class SyncMailerPreview < ActionMailer::Preview
  include UndeliveredPreview

  def daily_digest
    undelivered { SyncMailer.daily_digest(SyncDigest.new) }
  end
end
