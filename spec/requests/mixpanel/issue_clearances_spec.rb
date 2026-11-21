# encoding: UTF-8

require "rails_helper"

RSpec.describe "Clearing Mixpanel issues", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-12-11 12:00")) { example.run }
  }

  def rage(path) = {
    name: "$mp_rage_click",
    path: path,
    props: {"element" => "button"}
  }

  it "offers each kind its own dialog, from the last full quarter" do
    get mixpanel_issues_path

    page = Nokogiri::HTML5(response.body)
    %w[rage-click dead-click js-error].each do |kind|
      dialog = page.at_css("section[aria-labelledby='#{kind}'] dialog")
      expect(dialog.at_css("form")["action"]).to eq(mixpanel_clear_issues_path(kind.underscore))
      expect(dialog.at_css("input[name='mixpanel_issue_clearance[from]']")["value"]).to eq("2026-07-01")
      expect(dialog.at_css("input[name='mixpanel_issue_clearance[to]']")["value"]).to eq("2026-09-30")
      expect(dialog.ancestors("[data-controller=modal]").first["data-modal-open-value"]).to eq("false")
    end
    expect(page.css("dialog label").map { |label| label["for"] }.uniq.size).to eq(6)
  end

  it "clears the kind's events in the range" do
    mixpanel_visit(at: Time.zone.parse("2026-08-10 10:00"), pages: ["/a"], events: [rage("/a")])
    kept = mixpanel_visit(at: Time.zone.parse("2026-11-10 10:00"), pages: ["/a"], events: [rage("/a")])

    post mixpanel_clear_issues_path("rage_click"), params: {
      mixpanel_issue_clearance: {from: "2026-07-01", to: "2026-09-30"}
    }

    expect(response).to redirect_to(mixpanel_issues_path)
    expect(flash[:notice]).to eq("Cleared 1 rage click from 1 Jul, 2026 to 30 Sep, 2026.")
    expect(Mixpanel::Event.where(name: "$mp_rage_click").pluck(:session_id)).to eq([kept])
  end

  it "reopens that kind's dialog with the errors under the dates when the range is invalid" do
    post mixpanel_clear_issues_path("js_error"), params: {
      mixpanel_issue_clearance: {from: "2026-10-05", to: "2026-10-01"}
    }

    expect(response).to have_http_status(:unprocessable_content)
    page = Nokogiri::HTML5(response.body)
    open = page.css("[data-controller=modal]").select do |modal|
      modal["data-modal-open-value"] == "true"
    end
    expect(open.map do |modal|
      modal.ancestors("section").first["aria-labelledby"]
    end).to eq(["js-error"])
    expect(open.first.at_css("[role=alert] h2").text.squish).to eq("1 problem kept these script errors from being cleared")
    expect(open.first.text).to include("End date can't be before the start date")
  end
end
