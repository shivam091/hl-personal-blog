# encoding: UTF-8

# From the development database's own entries, so the mail is seen with real
# ones.
class AdminMailerPreview < ActionMailer::Preview
  include UndeliveredPreview

  # The latest entry a week old, as the launch job would pick it on its seventh day.
  def launch_report
    undelivered { AdminMailer.launch_report(week_old_report) }
  end

  private

  def week_old_report
    LaunchReport.new(
      FeedEntry.where(:published_at.lte => 7.days.ago).order(published_at: :desc).first,
      7
    )
  end
end
