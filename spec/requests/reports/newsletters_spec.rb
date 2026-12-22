# encoding: UTF-8

require "rails_helper"

RSpec.describe "Newsletter report", type: :request do
  around { |example|
    travel_to(Time.zone.parse("2026-10-12 12:00")) { example.run }
  }

  def page
    Nokogiri::HTML5(response.body)
  end

  it "shows empty states with no entries or sends" do
    get reports_newsletter_path

    expect(response).to have_http_status(:ok)
    expect(page.at_css("#signups-around-entries").parent.text).to include("Nothing published in")
    expect(page.at_css("#failure-reasons").parent.text).to include("No undelivered emails waiting.")
  end

  it "lists each entry's sign-ups either side of publishing, and the month's sends" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/a",
      name: "A post",
      type: "post",
      published_at: Time.zone.parse("2026-10-02 08:00"),
      last_modified_at: Time.zone.parse("2026-10-02 08:00"),
      notified_at: Time.zone.parse("2026-10-02 09:00"),
      notified_count: 3
    )
    NewsletterSubscriber.create!(
      email: "reader@example.com",
      subscribed_at: Time.zone.parse("2026-10-03 10:00")
    )

    get reports_newsletter_path

    expect(page.css("#signups-around-entries ~ div tbody td").map do |cell|
      cell.text.squish
    end).to eq(["A post", "2 Oct, 2026", "0", "1", "+1"])
    day = page.css("section[aria-labelledby=sends] g[data-tip]").map do |bar|
      JSON.parse(bar["data-tip"])
    end.find { |bar| bar["rows"].first["period"] == "Fri, 2 Oct 2026" }
    expect(day["rows"].first["value"]).to eq("3")
  end

  it "sums the sends by the bucket picked, in the CSV too" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/a",
      name: "A post",
      type: "post",
      published_at: Time.zone.parse("2026-10-02 08:00"),
      last_modified_at: Time.zone.parse("2026-10-02 08:00"),
      notified_at: Time.zone.parse("2026-10-02 09:00"),
      notified_count: 3
    )

    get reports_newsletter_path(sends_by: "week")

    expect(page.at_css("#sends").text.squish).to eq("Emails by week")
    expect(page.css("a[href*='export=sends']").map { |link| link["href"] }).to all(include("sends_by=week"))

    get reports_newsletter_path(format: :csv, export: "sends", sends_by: "week")

    expect(CSV.parse(response.body)).to include(["Week starting", "Sent", "Undelivered"], ["2026-09-28", "3", "0"])
  end

  it "counts emails sent in the chosen period only, against the period before" do
    FeedEntry.create!(
      url: "https://blog.example.com/post/a",
      name: "A post",
      type: "post",
      published_at: Time.zone.parse("2026-10-02 08:00"),
      last_modified_at: Time.zone.parse("2026-10-02 08:00"),
      notified_at: Time.zone.parse("2026-10-02 09:00"),
      notified_count: 3
    )
    FeedEntry.create!(
      url: "https://blog.example.com/post/old",
      name: "Old post",
      type: "post",
      published_at: Time.zone.parse("2026-05-02 08:00"),
      last_modified_at: Time.zone.parse("2026-05-02 08:00"),
      notified_at: Time.zone.parse("2026-05-02 09:00"),
      notified_count: 9
    )

    get reports_newsletter_path(from: "2026-10-01", to: "2026-10-11")

    sent = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Emails sent")
    end
    expect(sent.at_css("dd span").text.strip).to eq("3")
    expect(sent.at_css("dd[title]")["title"]).to eq("Compared with 20 Sep, 2026 – 30 Sep, 2026")
  end

  it "judges undelivered emails against the period before, and not with No comparison" do
    get reports_newsletter_path(from: "2026-10-01", to: "2026-10-11")

    undelivered = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Undelivered")
    end
    expect(undelivered.at_css("dd[title]")["title"]).to eq("Compared with 20 Sep, 2026 – 30 Sep, 2026")

    get reports_newsletter_path(from: "2026-10-01", to: "2026-10-11", compare: "off")

    undelivered = page.css("dl > div").find do |tile|
      tile.at_css("dt").text.include?("Undelivered")
    end
    expect(undelivered.at_css("dd[title]")).to be_nil
  end

  it "filters by country and exports as CSV" do
    NewsletterSubscriber.create!(
      email: "in@example.com",
      country: "IN",
      subscribed_at: Time.zone.parse("2026-10-05 10:00")
    )
    NewsletterSubscriber.create!(
      email: "us@example.com",
      country: "US",
      subscribed_at: Time.zone.parse("2026-10-05 10:00")
    )

    get reports_newsletter_path(country: "IN")

    tiles = page.css("dl > div").to_h do |tile|
      [tile.at_css("dt").xpath("text()").text.squish, tile.at_css("dd span").text.strip]
    end
    expect(tiles.values_at("List size", "New subscribers")).to eq(%w[1 1])
    expect(page.at_css("#period-country a[aria-current]").text.squish).to include("IN")

    get reports_newsletter_path(format: :csv, export: "sends", country: "IN")

    expect(response.media_type).to eq("text/csv")
    expect(CSV.parse(response.body).first).to eq(["Date", "Sent", "Undelivered"])
    expect(ExportRequest.count).to eq(1)
  end

  it "sets an entry's week after and its mail's rates against the period before, and not with No comparison" do
    %w[old a].zip(["2026-09-22", "2026-10-02"]).each do |name, day|
      FeedEntry.create!(
        url: "https://blog.example.com/post/#{name}",
        name: name,
        type: "post",
        published_at: Time.zone.parse("#{day} 08:00"),
        last_modified_at: Time.zone.parse("#{day} 08:00"),
        notified_at: Time.zone.parse("#{day} 09:00"),
        notified_count: 4
      )
      %w[a b c d].each do |reader|
        NewsletterEmailEvent.record("event" => "delivered", "email" => "#{reader}@example.com", "message-id" => "<#{name}#{reader}>", "tags" => ["https://blog.example.com/post/#{name}"])
      end
    end
    NewsletterEmailEvent.record("event" => "unique_opened", "email" => "a@example.com", "message-id" => "<olda>", "tags" => ["https://blog.example.com/post/old"])
    %w[a b].each do |reader|
      NewsletterEmailEvent.record("event" => "unique_opened", "email" => "#{reader}@example.com", "message-id" => "<a#{reader}>", "tags" => ["https://blog.example.com/post/a"])
    end
    2.times do |index|
      NewsletterSubscriber.create!(
        email: "o#{index}@example.com",
        subscribed_at: Time.zone.parse("2026-09-2#{3 + index} 10:00")
      )
    end
    NewsletterSubscriber.create!(
      email: "n@example.com",
      subscribed_at: Time.zone.parse("2026-10-03 10:00")
    )

    get reports_newsletter_path(from: "2026-10-01", to: "2026-10-11")

    expect(page.css("#signups-around-entries ~ div tbody td")[3].text.squish).to eq("1 (−50%)")
    expect(page.at_css("#opens-and-clicks").ancestors("section").first.css("tbody td")[3].text.squish).to include("50.0%", "(+100%)")

    get reports_newsletter_path(from: "2026-10-01", to: "2026-10-11", compare: "off")

    expect(page.css("#signups-around-entries ~ div tbody td")[3].text.squish).to eq("1")
    expect(page.at_css("#opens-and-clicks").ancestors("section").first.css("tbody td")[3].text).not_to include("(")
  end

  it "says when unsubscribes aren't recorded yet, and when Brevo hasn't posted events" do
    get reports_newsletter_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("No unsubscribes recorded yet")
    expect(page.at_css("#opens-and-clicks").parent.text).to include("No events from Brevo yet.")
  end

  it "shows sign-ups by form, who left and how, and each mail's opens and clicks" do
    NewsletterSubscriber.create!(
      email: "a@example.com",
      subscribed_at: Time.zone.parse("2026-10-01 10:00"),
      source: "footer",
      source_page: "/"
    )
    NewsletterUnsubscribe.collection.insert_one(
      "email" => "b@example.com",
      "subscribedAt" => Time.zone.parse("2026-09-01 10:00"),
      "unsubscribedAt" => Time.zone.parse("2026-10-02 10:00"),
      "method" => "one_click"
    )
    FeedEntry.create!(
      url: "https://blog.example.com/post/a",
      name: "A post",
      type: "post",
      published_at: Time.zone.parse("2026-10-02 08:00"),
      last_modified_at: Time.zone.parse("2026-10-02 08:00"),
      notified_at: Time.zone.parse("2026-10-02 09:00"),
      notified_count: 2
    )
    NewsletterEmailEvent.record("event" => "delivered", "email" => "a@example.com", "message-id" => "<a>", "tags" => ["https://blog.example.com/post/a"])
    NewsletterEmailEvent.record("event" => "opened", "email" => "a@example.com", "message-id" => "<a>", "tags" => ["https://blog.example.com/post/a"])

    get reports_newsletter_path

    expect(page.at_css("#unsubscribes-over-time").text.squish).to eq("Unsubscribes by day")
    expect(page.at_css("select#unsubscribes-by")["data-chart-granularity-param-value"]).to eq("unsubscribes_by")
    expect(page.at_css("#signups-by-source").parent.text).to include("Footer")
    expect(page.at_css("#unsubscribe-methods").parent.text).to include("One-click, from the mail app")
    expect(page.css("#opens-and-clicks ~ div tbody td").map do |cell|
      cell.text.squish
    end.drop(1)).to eq(["2", "1", "1 100.0%", "0 0.0%", "0", "0", "0"])
    split = JSON.parse(page.at_css("#opens-and-clicks ~ div li [data-tip]")["data-tip"])
    expect(split["rows"].map { |row| row["name"] }).to eq(["Clicked", "Opened, no click", "Not opened", "Bounced"])
  end
end
