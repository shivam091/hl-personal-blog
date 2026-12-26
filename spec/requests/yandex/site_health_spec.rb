# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex site health", type: :request do
  it "says when there's nothing yet" do
    get yandex_site_health_path

    expect(response.body).to include("No site health yet.")
  end

  it "shows the days, the problems found and the links" do
    Yandex::HealthDay.create!(date: Date.current - 1, in_search: 412, code_2xx: 30)
    Yandex::SiteProblem.create!(code: "NO_REGIONS", severity: "RECOMMENDATION", state: "PRESENT")
    Yandex::SiteProblem.create!(code: "SOFT_404", severity: "POSSIBLE_PROBLEM", state: "ABSENT")
    Yandex::Backlink.create!(source_url: "https://a.example/x", destination_url: "https://blog.example.com/")

    get yandex_site_health_path

    expect(response.body).to include("412", "No region is set for the site", "1 check passed", "https://a.example/x")
    expect(CGI.unescapeHTML(response.body)).not_to include("Missing pages don't answer with a 404")
  end

  it "lists the broken links within the blog with what's wrong" do
    Yandex::BrokenLink.create!(source_url: "https://blog.example.com/post/a", destination_url: "https://blog.example.com/gone", reason: "DISALLOWED_BY_USER")

    get yandex_site_health_path

    card = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=broken-links]").text
    expect(card).to include("/post/a", "/gone", "Missing, or kept from indexing")
  end

  it "exports the days" do
    Yandex::HealthDay.create!(date: Date.current, in_search: 5)

    get yandex_site_health_path(format: :csv)

    expect(CSV.parse(response.body).first).to include("Pages in search", "Crawled: 2xx (OK)")
  end

  it "queues a sync" do
    expect { post sync_yandex_site_health_path }.to change(SyncRequest, :count).by(1)

    expect(Yandex::SyncJob).to have_been_enqueued.with(only: ["site_health"], request_id: SyncRequest.latest("yandex_site_health").id.to_s)
  end
end
