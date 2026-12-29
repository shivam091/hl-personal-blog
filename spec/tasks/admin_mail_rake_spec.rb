# encoding: UTF-8

require "rails_helper"
require "rake"

RSpec.describe "admin_mail and sync_requests rake tasks" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  before do
    allow(SyncMailer).to receive(:notify_to) { "me@domain.com" }
    allow(PushSubscription).to receive(:notify)
  end

  def run(name)
    task = Rake::Task[name]
    task.reenable
    task.invoke
  end

  def mailed(subject)
    double(message: double(to: ["me@domain.com"], subject: subject))
  end

  it "pushes the digest to the devices that want it" do
    allow(SyncMailer).to receive(:daily_digest) {
      mailed("Sync digest: all 9 syncs passed")
    }

    expect { run("sync_requests:digest") }.to output(/Sync digest sent/).to_stdout

    expect(PushSubscription).to have_received(:notify).with(
      title: "Sync digest",
      body: "All 9 syncs passed",
      path: "/sync-requests",
      tag: "sync-digest",
      topic: "sync_digest"
    )
  end

  it "pushes a single attention flag to its own page, and several to the dashboard" do
    flag = Anomalies::Flag.new(
      title: "Search clicks fell",
      detail: "Down a third.",
      path: [:reports_google_insights_path, {}]
    )
    other = Anomalies::Flag.new(
      title: "Feed sync keeps failing",
      detail: "x",
      path: [:sync_requests_path, {}]
    )
    anomalies = instance_double(Anomalies, any?: true, flags: [flag])
    allow(Anomalies).to receive(:new) { anomalies }
    allow(AdminMailer).to receive(:attention) {
      mailed("Needs attention: Search clicks fell")
    }

    expect { run("admin_mail:attention") }.to output(/Sent to/).to_stdout
    expect(PushSubscription).to have_received(:notify).with(
      title: "Needs attention: Search clicks fell",
      body: "Down a third.",
      path: "/reports/google-insights",
      tag: "attention",
      topic: "attention"
    )

    allow(anomalies).to receive(:flags) { [flag, other] }
    expect { run("admin_mail:attention") }.to output(/Sent to/).to_stdout
    expect(PushSubscription).to have_received(:notify).with(
      hash_including(body: "Search clicks fell, Feed sync keeps failing", path: "/", topic: "attention")
    )
  end

  it "pushes nothing when nothing needs attention" do
    allow(Anomalies).to receive(:new) {
      instance_double(Anomalies, any?: false)
    }

    expect { run("admin_mail:attention") }.to output(/Nothing needs attention/).to_stdout
    expect(PushSubscription).not_to have_received(:notify)
  end

  it "pushes the monitoring review reminder to the devices that want it" do
    allow(AdminMailer).to receive(:monitoring_review) {
      mailed("Review the monitoring data before Monday's clear")
    }

    expect { run("admin_mail:monitoring_review") }.to output(/Sent to/).to_stdout
    expect(PushSubscription).to have_received(:notify).with(hash_including(
      path: "/reports/requests",
      topic: "monitoring_review"
    ))
  end
end
