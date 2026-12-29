# encoding: UTF-8

require "rails_helper"

RSpec.describe SyncRequest do
  let!(:enqueued) { stub_sync_kinds }

  def result(created: 0, updated: 0, unchanged: 0, errors: [])
    SyncResult.new(created, updated, unchanged, errors)
  end

  describe ".track" do
    it "records a sync run without a request, and returns its result" do
      returned = travel_to(Time.zone.local(2026, 10, 12, 12)) do
        described_class.track("posts", trigger: "rake", **described_class.range(7)) do
          result(created: 2, updated: 1)
        end
      end

      expect(returned.created).to eq(2)
      expect(described_class.first).to have_attributes(
        kind: "posts",
        trigger: "rake",
        status: "succeeded",
        from_date: Date.new(2026, 10, 6),
        to_date: Date.new(2026, 10, 12),
        created_count: 2,
        updated_count: 1,
        unchanged_count: 0,
        error_count: 0,
        rows: 3
      )
      expect(described_class.first.duration).to be >= 0
    end

    it "updates the request a job was enqueued for" do
      request = described_class.create!(kind: "posts", trigger: "admin")

      described_class.track("posts", request_id: request.id.to_s) do
        result(unchanged: 5)
      end

      expect(described_class.count).to eq(1)
      expect(request.reload).to have_attributes(trigger: "admin", status: "succeeded", unchanged_count: 5)
    end

    it "starts a new request when the one enqueued was deleted meanwhile" do
      described_class.track("posts", request_id: BSON::ObjectId.new.to_s) do
        result
      end

      expect(described_class.first).to have_attributes(trigger: "job", status: "succeeded")
    end

    it "counts errors alongside rows as partial, and errors alone as failed" do
      described_class.track("posts") do
        result(created: 1, errors: ["one bad post"])
      end
      described_class.track("pages") { result(errors: ["unreachable"]) }

      expect(described_class.find_by(kind: "posts")).to have_attributes(status: "partial", error_count: 1, error_messages: ["one bad post"])
      expect(described_class.find_by(kind: "pages")).to have_attributes(status: "failed", error_messages: ["unreachable"])
    end

    it "stores only the first errors of a long run, but counts them all" do
      described_class.track("posts") do
        result(errors: (1..30).map { "post #{it} failed" })
      end

      expect(described_class.first).to have_attributes(error_count: 30)
      expect(described_class.first.error_messages.size).to eq(described_class::MAX_STORED_ERRORS)
    end

    it "marks a sync that raised as failed and lets the error through" do
      expect { described_class.track("posts") { raise ArgumentError, "boom" } }.to raise_error(ArgumentError, "boom")

      expect(described_class.first).to have_attributes(status: "failed", error_messages: ["ArgumentError: boom"])
      expect(described_class.first.finished_at).to be_present
    end

    it "masks keys in the URLs its errors name, whether returned or raised" do
      described_class.track("posts") do
        result(errors: ["403 for GET https://api.example.com/v1?q=css&key=secret-key"])
      end
      expect {
        described_class.track("pages") do
          raise ArgumentError, "for GET https://api.example.com/v1?token=secret-token"
        end
      }
        .to raise_error(ArgumentError)

      expect(described_class.find_by(kind: "posts").error_messages).to eq(["403 for GET https://api.example.com/v1?q=css&key=%5BFILTERED%5D"])
      expect(described_class.find_by(kind: "pages").error_messages).to eq(["ArgumentError: for GET https://api.example.com/v1?token=%5BFILTERED%5D"])
    end
  end

  describe ".redact_stored" do
    it "masks keys in errors stored before they were masked, and counts the requests changed" do
      leaked = described_class.create!(
        kind: "posts",
        error_messages: ["for GET https://api.example.com/v1?key=secret-key", "plain"]
      )
      clean = described_class.create!(
        kind: "pages",
        error_messages: ["for GET https://api.example.com/v1?page=2"]
      )

      expect(described_class.redact_stored).to eq(1)
      expect(leaked.reload.error_messages).to eq(["for GET https://api.example.com/v1?key=%5BFILTERED%5D", "plain"])
      expect(clean.reload.error_messages).to eq(["for GET https://api.example.com/v1?page=2"])
    end
  end

  describe ".enqueue and #resync" do
    it "queues the kind's job for the request" do
      request = described_class.enqueue("posts")

      expect(request).to have_attributes(status: "queued", trigger: "admin")
      expect(enqueued).to eq([request])
    end

    it "runs the same sync again as a new request" do
      original = described_class.create!(
        kind: "pages",
        trigger: "rake",
        status: "failed"
      )

      resync = original.resync

      expect(resync).to have_attributes(kind: "pages", trigger: "resync", status: "queued")
      expect(resync.id).not_to eq(original.id)
      expect(enqueued).to eq([resync])
    end
  end

  it "shows a request unfinished for longer than any sync takes as stalled" do
    fresh = described_class.create!(kind: "posts", status: "running")
    old = travel_to(1.hour.ago) { described_class.create!(kind: "posts") }
    done = travel_to(1.hour.ago) do
      described_class.create!(kind: "posts", status: "succeeded")
    end

    expect([fresh, old, done].map(&:display_status)).to eq(%w[running stalled succeeded])
    expect([fresh, old, done].map(&:in_progress?)).to eq([true, false, false])
  end

  it "gives a run over many pages longer before it reads as stalled" do
    stub_const("SyncRequest::STALE_AFTER_PER_PAGE", {"posts" => 45.seconds}.freeze)
    whole_blog, batch = travel_to(2.hours.ago) do
      [500, 30].map do |limit|
        described_class.create!(kind: "posts", status: "running", limit: limit)
      end
    end

    expect([whole_blog, batch].map(&:display_status)).to eq(%w[running stalled])
  end

  it "dates a page's data from the last sync that brought any in" do
    travel_to(2.days.ago) do
      described_class.track("posts") { result(created: 1) }
    end
    travel_to(1.day.ago) do
      described_class.track("posts") { result(created: 1, errors: ["one bad"]) }
    end
    described_class.track("posts") { result(errors: ["down"]) }
    described_class.track("pages") { result(created: 1) }

    expect(described_class.last_completed("posts").status).to eq("partial")
    expect(described_class.latest("posts").status).to eq("failed")
  end

  describe "notifications" do
    before { allow(PushSubscription).to receive(:notify) }

    it "pushes a failed sync under its topic, tagged by kind, with its first error" do
      described_class.track("posts") do
        result(errors: ["unreachable", "also bad"])
      end

      expect(PushSubscription).to have_received(:notify).with(
        title: "Blog posts sync failed",
        body: "Blog feed: unreachable",
        path: "/sync-requests?status=failed",
        tag: "sync-posts",
        topic: "sync_failed"
      )
    end

    it "pushes a sync that raised, and still lets the error through" do
      expect { described_class.track("pages") { raise ArgumentError, "boom" } }.to raise_error(ArgumentError)

      expect(PushSubscription).to have_received(:notify).with(hash_including(
        body: "Blog sitemap: ArgumentError: boom",
        topic: "sync_failed"
      ))
    end

    it "pushes a pass and a partial run under topics of their own, for the devices that want them" do
      described_class.track("posts") { result(created: 2, updated: 1) }
      described_class.track("posts") do
        result(created: 1, errors: ["one bad post"])
      end

      expect(PushSubscription).to have_received(:notify).with(
        title: "Blog posts sync succeeded",
        body: "Blog feed: 2 new, 1 updated",
        path: "/sync-requests?status=succeeded",
        tag: "sync-posts",
        topic: "sync_succeeded"
      )
      expect(PushSubscription).to have_received(:notify).with(hash_including(
        title: "Blog posts sync finished with errors",
        body: "Blog feed: one bad post",
        topic: "sync_partial"
      ))
    end
  end

  it "only accepts registered kinds, triggers and statuses" do
    expect(described_class.new(kind: "nope")).not_to be_valid
    expect(described_class.new(kind: "posts", trigger: "nope")).not_to be_valid
    expect(described_class.new(kind: "posts", status: "nope")).not_to be_valid
  end
end

RSpec.describe SyncRequest, "with the kinds it ships with" do
  it "queues a range of days for a daily report" do
    request = described_class.enqueue("search_console_performance", from_date: Date.new(2026, 10, 1), to_date: Date.new(2026, 10, 10))

    expect(request).to have_attributes(status: "queued", trigger: "admin", days: 10)
    expect(Google::SearchConsole::SyncJob).to have_been_enqueued.with(10, "2026-10-10", only: ["performance"], request_id: request.id.to_s)
  end

  it "resyncs the same batch of URL inspections" do
    original = described_class.create!(
      kind: "url_inspections",
      trigger: "rake",
      status: "failed",
      limit: 25
    )

    resync = original.resync

    expect(resync).to have_attributes(kind: "url_inspections", trigger: "resync", limit: 25)
    expect(Google::SearchConsole::SyncJob).to have_been_enqueued.with(only: ["url_inspections"], limit: 25, request_id: resync.id.to_s)
  end

  it "still lists the runs of a kind since dropped, without offering to run it again" do
    request = described_class.new(
      kind: "image_inspections",
      trigger: "rake",
      status: "succeeded"
    )

    expect(request).to have_attributes(retired?: true, section: "Image inspections", source: "No longer synced")
    expect(described_class.new(kind: "url_inspections").retired?).to be(false)
  end
end
