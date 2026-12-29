# encoding: UTF-8

namespace :admin_mail do
  # Failing rather than skipping, so a missing address shows as a failed run.
  task recipient: :environment do
    abort "No recipient configured (credentials mailer.notify_to)" if SyncMailer.notify_to.blank?
  end

  desc "Mail credentials mailer.notify_to each entry's report on its 7th and 30th day"
  task launch_reports: :recipient do
    puts "Launch reports sent: #{LaunchReportsJob.perform_now}"
  end

  desc "Mail credentials mailer.notify_to the dashboard's Needs attention items, if there are any"
  task attention: :recipient do
    anomalies = Anomalies.new
    next puts("Nothing needs attention") unless anomalies.any?

    message = AdminMailer.attention(anomalies).message
    puts "Sent to #{Array(message.to).join(", ")}: #{message.subject}"
    flags = anomalies.flags
    routes = Rails.application.routes.url_helpers
    # Several open the dashboard, since it's the one page that lists them all.
    path = if flags.one? && flags.first.path
      routes.public_send(*flags.first.path)
    else
      routes.root_path
    end
    PushSubscription.notify(
      title: message.subject,
      body: flags.one? ? flags.first.detail : flags.map(&:title).join(", "),
      path: path,
      tag: "attention",
      topic: "attention"
    )
  end

  desc "Mail credentials mailer.notify_to a reminder to review the monitoring data before it is cleared"
  task monitoring_review: :recipient do
    message = AdminMailer.monitoring_review.message
    puts "Sent to #{Array(message.to).join(", ")}: #{message.subject}"
    PushSubscription.notify(
      title: "Review the monitoring data",
      body: "Request logs, external calls and sync requests are cleared on Monday.",
      path: Rails.application.routes.url_helpers.reports_requests_path,
      tag: "monitoring-review",
      topic: "monitoring_review"
    )
  end
end
