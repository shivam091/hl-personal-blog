# encoding: UTF-8

require "rails_helper"

RSpec.describe "Yandex re-crawl services" do
  let(:client) { instance_double(Yandex::ApiClient, setup_problem: nil) }
  let(:urls) { %w[a b c].map { |path| "https://blog.example.com/#{path}" } }

  describe Yandex::RecrawlSubmitService do
    def quota(left)
      allow(client).to receive(:get).with("recrawl/quota").and_return("daily_quota" => 30, "quota_remainder" => left)
    end

    def submit(urls = nil)
      described_class.call(urls: urls, client: client)
    end

    def refusal(message, status)
      Yandex::ApiClient::Error.new(message, status: status)
    end

    it "sends what today's quota allows and counts the rest" do
      quota(2)
      allow(client).to receive(:post) { |_path, body| {"task_id" => "task-#{body[:url].last}"} }

      result = submit(urls)

      expect(client).to have_received(:post).with("recrawl/queue", {url: urls.first})
      expect(result.created).to eq(2)
      expect(result.errors).to eq(["Yandex's daily quota allows 2 more, so 1 of 3 weren't sent. Send them tomorrow."])
      expect(Yandex::RecrawlRequest.order(url: :asc).pluck(:task_id, :state)).to eq([["task-a", "IN_PROGRESS"], ["task-b", "IN_PROGRESS"]])
    end

    it "sends nothing once the quota is spent" do
      quota(0)
      allow(client).to receive(:post)

      expect(submit(urls).errors.first).to start_with("Yandex's daily re-crawl quota is used up")
      expect(client).not_to have_received(:post)
    end

    it "keeps a refusal with its page, and doesn't count one already asked for as a failure" do
      quota(10)
      allow(client).to receive(:post).with("recrawl/queue", {url: urls[0]}).and_raise(refusal("URL_ALREADY_ADDED", 409))
      allow(client).to receive(:post).with("recrawl/queue", {url: urls[1]}).and_raise(refusal("INVALID_URL (HTTP 400)", 400))
      allow(client).to receive(:post).with("recrawl/queue", {url: urls[2]}).and_return("task_id" => "task-c")

      result = submit(urls)

      expect(result).to have_attributes(created: 1, unchanged: 1, errors: ["#{urls[1]}: INVALID_URL (HTTP 400)"])
      expect(Yandex::RecrawlRequest.find_by(url: urls[1])).to have_attributes(state: "REFUSED", error: "INVALID_URL (HTTP 400)")
    end

    it "stops when the quota runs out midway" do
      quota(10)
      allow(client).to receive(:post).and_raise(refusal("QUOTA_EXCEEDED", 429))

      expect(submit(urls).errors).to eq(["Yandex's daily re-crawl quota ran out, so 3 of 3 weren't sent. Send them tomorrow."])
      expect(client).to have_received(:post).once
      expect(Yandex::RecrawlRequest.count).to eq(0)
    end

    it "stops once Yandex fails several pages in a row" do
      quota(10)
      allow(client).to receive(:post).and_raise(refusal("timeout", nil))

      expect(submit([*urls, "https://blog.example.com/d"]).errors.last).to eq("Stopped after 3 failures in a row, with 1 left unsent")
      expect(client).to have_received(:post).exactly(3).times
    end

    it "sends the waiting pages when given none" do
      quota(10)
      allow(client).to receive(:post).and_return("task_id" => "task-1")
      page = SitemapPage.create!(url: "https://blog.example.com/new", last_modified_at: Time.utc(2026, 12, 1))

      submit

      expect(client).to have_received(:post).once.with("recrawl/queue", {url: page.url})
    end
  end

  describe Yandex::RecrawlSyncService do
    it "settles what was asked here and adds what was asked on Webmaster" do
      Yandex::RecrawlRequest.create!(task_id: "one", url: urls[0], state: "IN_PROGRESS", requested_at: Time.utc(2026, 12, 1))
      tasks = [
        {"task_id" => "one", "url" => urls[0], "added_time" => "2026-12-01T03:00:00,000+0300", "state" => "DONE"},
        {"task_id" => "two", "url" => urls[1], "added_time" => "2026-12-02T03:00:00,000+0300", "state" => "FAILED"}
      ]
      allow(client).to receive(:get).with("recrawl/queue", hash_including(offset: 0)).and_return("tasks" => tasks)
      allow(client).to receive(:get).with("recrawl/queue", hash_including(offset: 2)).and_return("tasks" => [])

      result = described_class.call(client: client)

      expect(result).to have_attributes(created: 1, updated: 1, errors: [])
      expect(Yandex::RecrawlRequest.order(task_id: :asc).pluck(:state)).to eq(%w[DONE FAILED])
      expect(Yandex::RecrawlRequest.find_by(task_id: "two").requested_at).to eq(Time.utc(2026, 12, 2))
    end
  end
end
