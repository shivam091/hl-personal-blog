# encoding: UTF-8

require "rails_helper"

RSpec.describe "Seznam crawl and indexing", type: :request do
  def card(id)
    Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=#{id}]").text.squish
  end

  it "sits under Other services and says when there's nothing yet" do
    get seznam_indexing_path

    expect(response.body).to include("No figures yet.")
    crumbs = Nokogiri::HTML5(response.body).css("nav[aria-label=Breadcrumb] li").map do |crumb|
      crumb.text.squish
    end
    expect(crumbs).to eq(["Dashboard", "Other services", "Seznam", "Crawl and indexing"])
  end

  it "shows the days and the addresses with trouble or missing from the sitemap" do
    SitemapPage.create!(
      url: "https://blog.example.com/post/known",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    Seznam::IndexDay.create!(
      date: Date.current - 1,
      indexed: 412,
      downloaded: 430
    )
    Seznam::IndexDay.create!(date: Date.current, indexed: 413, downloaded: 431)
    {
      "error" => %w[broken],
      "redirect" => %w[moved],
      "index" => %w[known/ stray]
    }.each do |kind, paths|
      paths.each do |path|
        Seznam::SampleUrl.create!(
          kind: kind,
          url: "https://blog.example.com/post/#{path}",
          first_seen_on: Date.current
        )
      end
    end

    get seznam_indexing_path

    expect(response.body).to include("413", "431")
    expect(card("errors")).to include("/post/broken")
    expect(card("redirects")).to include("/post/moved")
    expect(card("outside-sitemap")).to include("/post/stray")
    expect(card("outside-sitemap")).not_to include("/post/known")
  end

  it "counts the visits from Seznam search and its assistant apart, by the page they began on" do
    get seznam_indexing_path
    expect(card("seznam-visits")).to include("Mixpanel hasn't synced any days")

    Mixpanel::Event.create!(
      _id: "e1",
      name: "page_viewed",
      date: Date.current,
      session_id: "a"
    )
    get seznam_indexing_path
    expect(card("seznam-visits")).to include("No visits from Seznam")

    {
      "a" => "search.seznam.cz",
      "b" => "search.seznam.cz",
      "c" => "asistent.seznam.cz"
    }.each do |id, domain|
      Mixpanel::Session.create!(
        _id: id,
        device_id: id,
        date: Date.current,
        referring_domain: domain,
        landing_path: "/post/a"
      )
    end
    get seznam_indexing_path
    expect(card("seznam-visits")).to include("2 visits from Seznam search and 1 from its AI assistant")
    row = Nokogiri::HTML5(response.body).at_css("section[aria-labelledby=seznam-visits] tbody tr")
    expect(row.css("td").map { |cell| cell.text.squish }.last(2)).to eq(%w[2 1])
  end

  it "exports the days" do
    Seznam::IndexDay.create!(date: Date.current, indexed: 5)

    get seznam_indexing_path(format: :csv)

    expect(CSV.parse(response.body).first).to include("Pages in the index", "Pages with errors")
  end

  it "queues a sync" do
    expect { post sync_seznam_indexing_path }.to change(SyncRequest, :count).by(1)

    expect(Seznam::SyncJob).to have_been_enqueued.with(only: ["indexing"], request_id: SyncRequest.latest("seznam_indexing").id.to_s)
  end
end
