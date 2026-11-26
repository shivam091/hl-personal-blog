# encoding: UTF-8

require "rails_helper"

RSpec.describe IndexNowSubmitService do
  let(:stubs) { Faraday::Adapter::Test::Stubs.new }
  let(:connection) {
    Faraday.new do |faraday|
      faraday.response :raise_error; faraday.adapter :test, stubs
    end
  }
  let(:key) { "0123456789abcdef" }
  let(:sent) { [] }

  def page(path, modified: Time.utc(2026, 12, 1), submitted: nil, **fields)
    SitemapPage.create!(
      url: "https://blog.example.com#{path}",
      last_modified_at: modified,
      **fields
    ).tap do |created|
      Bing::IndexNowPage.create!(
        sitemap_page: created,
        submitted_at: submitted
      ) if submitted
    end
  end

  def answer_for(page)
    Bing::IndexNowPage.find_by(sitemap_page_id: page.id)
  end

  def state_of(page)
    Bing::IndexNowPage.state(page.reload, answer_for(page))
  end

  def submit(pages = Bing::IndexNowPage.waiting_pages)
    described_class.call(pages: pages, key: key, site: "https://blog.example.com", connection: connection)
  end

  def serve_key(body = key)
    stubs.get("https://blog.example.com/#{key}.txt") { [200, {}, body] }
  end

  def answer(status, body = "")
    stubs.post(described_class::ENDPOINT) do |env|
      sent << JSON.parse(env.body)
      [status, {}, body]
    end
  end

  it "sends the waiting pages on the blog and marks them accepted, leaving the rest" do
    new_page = page("/new")
    changed = page("/changed", modified: Time.utc(2026, 12, 10), submitted: Time.utc(2026, 12, 5))
    done = page("/done", submitted: Time.utc(2026, 12, 5))
    SitemapPage.create!(
      url: "https://elsewhere.example/page",
      last_modified_at: Time.utc(2026, 12, 1)
    )
    serve_key
    answer(202)

    expect(submit.summary).to eq("0 created, 2 updated, 0 unchanged, 0 failed")
    expect(sent.first).to include("host" => "blog.example.com", "key" => key, "keyLocation" => "https://blog.example.com/#{key}.txt")
    expect(sent.first["urlList"]).to contain_exactly(new_page.url, changed.url)
    expect([new_page, changed].map { |found| state_of(found) }).to eq(%i[accepted accepted])
    expect(answer_for(new_page).status).to eq(202)
    expect(answer_for(done).attempted_at).to be_nil
  end

  it "sends a page removed from the sitemap once, so IndexNow learns it went" do
    removed = page("/gone", submitted: Time.utc(2026, 12, 5), removed_from_sitemap_at: Time.utc(2026, 12, 8))
    serve_key
    answer(200)

    submit

    expect(sent.first["urlList"]).to eq([removed.url])
    expect(state_of(removed)).to eq(:removal_sent)
    expect(Bing::IndexNowPage.waiting_page_ids).to be_empty
  end

  it "keeps a refused page waiting, with IndexNow's reason" do
    refused = page("/new")
    serve_key
    answer(422, "URLs don't belong to the host")

    result = submit

    expect(result).to be_failed
    expect(result.errors.first).to eq("IndexNow refused 1 page: HTTP 422: URLs don't belong to the host")
    expect(answer_for(refused)).to have_attributes(status: 422, submitted_at: nil)
    expect(state_of(refused)).to eq(:refused)
    expect(Bing::IndexNowPage.waiting_pages.to_a).to eq([refused])
  end

  it "keeps a page refused after an earlier acceptance waiting" do
    refused = page("/known", submitted: Time.utc(2026, 12, 5))
    serve_key
    answer(422)

    submit(SitemapPage.all)

    expect(answer_for(refused)).to have_attributes(submitted_at: Time.utc(2026, 12, 5), error: "HTTP 422")
    expect(Bing::IndexNowPage.waiting_pages.to_a).to eq([refused])
  end

  it "sends nothing when the blog doesn't serve the key" do
    page("/new")
    serve_key("something else")

    expect(submit.errors).to eq(["IndexNow: the key file at https://blog.example.com/#{key}.txt is missing or doesn't match"])
    expect(sent).to be_empty
  end

  it "says when no key is configured" do
    expect(described_class.call(pages: SitemapPage.all, key: nil, connection: connection).errors).to eq([described_class::NOT_CONFIGURED])
  end
end
