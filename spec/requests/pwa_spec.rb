# encoding: UTF-8

require "rails_helper"

RSpec.describe "Progressive web app", :signed_out, type: :request do
  it "lists shortcuts to the pages most often opened, each to a real page" do
    get pwa_manifest_path(format: :json)

    shortcuts = response.parsed_body.fetch("shortcuts")
    expect(shortcuts.pluck("name")).to eq(["Dashboard", "Failed syncs", "Sync health", "Request report",
      "Search insights", "Analytics insights", "Content report", "Countries"])
    expect(shortcuts.pluck("url")).to include("/sync-requests?status=failed")
    shortcuts.each { |shortcut| expect(Rails.application.routes.recognize_path(shortcut["url"].split("?").first)).to be_present }
  end

  it "shows a push and opens its page when clicked" do
    get pwa_service_worker_path

    expect(response.body).to include('addEventListener("push"', 'addEventListener("notificationclick"')
  end
end
