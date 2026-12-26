# encoding: UTF-8

namespace :admin_mail do
  desc "Mail credentials mailer.notify_to each entry's report on its 7th and 30th day"
  task launch_reports: :environment do
    # Failing rather than skipping, so a missing address shows as a failed run.
    abort "No recipient configured (credentials mailer.notify_to)" if SyncMailer.notify_to.blank?

    puts "Launch reports sent: #{LaunchReportsJob.perform_now}"
  end

  desc "Mail credentials mailer.notify_to the dashboard's Needs attention items, if there are any"
  task attention: :environment do
    abort "No recipient configured (credentials mailer.notify_to)" if SyncMailer.notify_to.blank?

    anomalies = Anomalies.new
    next puts("Nothing needs attention") unless anomalies.any?

    message = AdminMailer.attention(anomalies).message
    puts "Sent to #{Array(message.to).join(", ")}: #{message.subject}"
    flags = anomalies.flags
    routes = Rails.application.routes.url_helpers
    # Several open the dashboard, since it's the one page that lists them all.
    path = flags.one? && flags.first.path ? routes.public_send(*flags.first.path) : routes.root_path
    PushSubscription.notify(
      title: message.subject,
      body: flags.one? ? flags.first.detail : flags.map(&:title).join(", "),
      path: path,
      tag: "attention",
      topic: "attention"
    )
  end

  desc "Mail credentials mailer.notify_to a reminder to review the monitoring data before it is cleared"
  task monitoring_review: :environment do
    abort "No recipient configured (credentials mailer.notify_to)" if SyncMailer.notify_to.blank?

    message = AdminMailer.monitoring_review.message
    puts "Sent to #{Array(message.to).join(", ")}: #{message.subject}"
    PushSubscription.notify(
      title: "Review the monitoring data",
      body: "Request logs, external calls and sync requests are cleared on Monday.",
      path: Rails.application.routes.url_helpers.request_report_path,
      tag: "monitoring-review",
      topic: "monitoring_review"
    )
  end
end
