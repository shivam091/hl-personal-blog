# encoding: UTF-8

require "rails_helper"

RSpec.describe "Newsletter subscribers", type: :request do
  before do
    NewsletterSubscriber.collection.insert_many((1..30).map do |n|
      {
        "email" => format("reader%02d@%s.com", n, n.even? ? "gmail" : "proton"),
        "subscribedAt" => Time.utc(2026, 9, n)
      }
    end)
  end

  def emails
    response.body.scan(/reader\d+@\w+\.com/).uniq
  end

  it "lists the newest subscribers first, paginated on the server" do
    get newsletter_subscribers_path

    expect(response).to have_http_status(:ok)
    expect(emails.first).to eq("reader30@gmail.com")
    subscriber = NewsletterSubscriber.find_by(email: "reader30@gmail.com")
    expect(response.body).to include(newsletter_subscriber_path(subscriber))

    get newsletter_subscribers_path(page: 2)
    expect(emails).to eq(%w[reader05@proton.com reader04@gmail.com reader03@proton.com reader02@gmail.com reader01@proton.com])
  end

  it "charts the searched list's size week by week and maps where its subscribers are" do
    NewsletterSubscriber.collection.update_many({"email" => /proton/}, {"$set" => {"country" => "in"}})

    travel_to(Time.zone.parse("2026-10-12 12:00")) do
      get newsletter_subscribers_path(q: "proton", list_size_by: "week")
    end

    page = Nokogiri::HTML5(response.body)
    weeks = page.css("section[aria-labelledby=subscriber-growth] rect[data-tip]").map do |hit|
      JSON.parse(hit["data-tip"])
    end
    expect(weeks.first["title"]).to eq("Week 1")
    expect(weeks.map { |week| week["rows"].first["value"] }).to eq(%w[3 7 10 14 15 15 15])
    india = page.css("#subscriber-countries ~ div path").find do |path|
      JSON.parse(path["data-tip"])["title"] == "🇮🇳 India"
    end
    expect(JSON.parse(india["data-tip"])["rows"]).to eq([
      {"value" => "15", "name" => "Subscribers"}
    ])
  end

  it "charts the list's size by week once it spans months, and keeps another bucket picked in the page's links" do
    travel_to(Time.zone.parse("2026-10-12 12:00")) do
      get newsletter_subscribers_path
    end

    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("#subscriber-growth").text.squish).to eq("List size by week")
    expect(page.css("select#list-size-by option").map do |option|
      option["value"]
    end).to eq(%w[day week month])

    travel_to(Time.zone.parse("2026-10-12 12:00")) do
      get newsletter_subscribers_path(list_size_by: "month")
    end

    expect(Nokogiri::HTML5(response.body).css("a[rel=next]").map do |link|
      link["href"]
    end).to all(include("list_size_by=month"))
  end

  it "searches by email and sorts by it" do
    get newsletter_subscribers_path(q: "proton", sort: "email", direction: "asc")

    expect(emails).to all(end_with("@proton.com"))
    expect(emails.first).to eq("reader01@proton.com")
  end

  it "exports every matching subscriber as CSV, not just the current page" do
    get newsletter_subscribers_path(format: :csv, q: "gmail")

    expect(response.media_type).to eq("text/csv")
    rows = CSV.parse(response.body)
    expect(rows.first).to eq(NewsletterSubscriber::CSV_HEADERS)
    expect(rows.size).to eq(16)
    expect(rows.second).to eq(["reader30@gmail.com", nil, "2026-09-30T00:00:00.000Z"])
  end

  it "shows an empty state" do
    NewsletterSubscriber.delete_all
    get newsletter_subscribers_path
    expect(response.body).to include("No subscribers yet.")
  end

  it "shows a subscriber with the messages they sent, matched regardless of case" do
    subscriber = NewsletterSubscriber.find_by(email: "reader30@gmail.com")
    Message.collection.insert_many([
      {
        "name" => "Reader",
        "email" => "Reader30@Gmail.com",
        "message" => "Loved the post",
        "createdAt" => Time.utc(2026, 9, 1)
      },
      {
        "name" => "Someone",
        "email" => "other@domain.com",
        "message" => "Not theirs",
        "createdAt" => Time.utc(2026, 9, 2)
      }
    ])

    get newsletter_subscriber_path(subscriber)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("reader30@gmail.com", "Loved the post")
    expect(response.body).not_to include("Not theirs")
  end

  it "shows which form a subscriber signed up through" do
    subscriber = NewsletterSubscriber.create!(
      email: "a@example.com",
      subscribed_at: Time.current,
      source: "article_end",
      source_page: "/post/a"
    )
    NewsletterSubscriber.create!(
      email: "b@example.com",
      subscribed_at: Time.current
    )

    get newsletter_subscribers_path(q: "example.com")
    rows = Nokogiri::HTML5(response.body).css("tbody tr")
    expect(rows.map { |row| row.css("td")[3].text.squish }).to contain_exactly("End of an article", "Unknown")

    get newsletter_subscriber_path(subscriber)
    expect(Nokogiri::HTML5(response.body).at_css("#subscriber").parent.text).to include("End of an article", "/post/a")
  end

  it "unsubscribes a subscriber from the list" do
    subscriber = NewsletterSubscriber.find_by(email: "reader30@gmail.com")
    get newsletter_subscribers_path
    expect(response.body).to include(%(action="#{newsletter_subscriber_path(subscriber)}"))

    delete newsletter_subscriber_path(subscriber)

    expect(response).to redirect_to(newsletter_subscribers_path)
    expect(flash[:notice]).to eq("Unsubscribed reader30@gmail.com.")
    expect(NewsletterSubscriber.where(id: subscriber.id)).not_to exist
  end
end
