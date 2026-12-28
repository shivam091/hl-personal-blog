# encoding: UTF-8

require "rails_helper"

RSpec.describe "Progressive web app", :signed_out, type: :request do
  it "lists shortcuts to the pages most often opened, each to a real page" do
    get pwa_manifest_path(format: :json)

    shortcuts = response.parsed_body.fetch("shortcuts")
    expect(shortcuts.pluck("name")).to eq(["Google insights", "Mixpanel", "Content report", "Countries"])
    shortcuts.each do |shortcut|
      expect(Rails.application.routes.recognize_path(shortcut["url"])).to be_present
    end
  end
end
