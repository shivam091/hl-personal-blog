# encoding: UTF-8

require "rails_helper"

RSpec.describe ChartGranularity do
  let(:days) { (Date.new(2026, 9, 28)..Date.new(2026, 10, 6)).to_a }

  it "sums days into Monday weeks, leaving a bucket with nothing known blank" do
    weeks = described_class.new({by: "week"})

    expect(weeks.dates(days)).to eq([Date.new(2026, 9, 28), Date.new(2026, 10, 5)])
    expect(weeks.sums(days, [1] * 7 + [nil, nil])).to eq([7, nil])
    expect(weeks.events(Date.new(2026, 10, 6) => ["A"], Date.new(2026, 10, 5) => ["B"])).to eq(Date.new(2026, 10, 5) => %w[A B])
    expect(weeks.query).to eq(by: "week")
  end

  it "sums days into calendar years" do
    years = described_class.new({by: "year"})
    dates = [Date.new(2025, 12, 31), Date.new(2026, 1, 1), Date.new(2026, 6, 1)]

    expect(years.dates(dates)).to eq([Date.new(2025, 1, 1), Date.new(2026, 1, 1)])
    expect(years.sums(dates, [1, 2, 3])).to eq([1, 5])
  end

  it "buckets another period's days as it does this one's, and starts weeks on the day asked" do
    weeks = described_class.new({by: "week"})
    period = Struct.new(:from, :to).new(days.first, days.last)

    expect(weeks.sums_for(period, [1] * 9)).to eq([7, 2])
    expect(described_class.buckets(:sunday).fetch("week").(Date.new(2026, 10, 6))).to eq(Date.new(2026, 10, 4))
    expect(described_class::OPTIONS.map(&:last)).to eq(%w[day week month year])
  end

  it "opens on a page's own bucket where the period is long enough for it, keeping that out of the URL" do
    month = Period.new({from: "2026-09-01", to: "2026-09-28"})
    week = Period.new({from: "2026-09-01", to: "2026-09-07"})

    weekly = described_class.new({}, period: month, default: "week")
    expect([weekly.by, weekly.query]).to eq(["week", {}])
    expect(described_class.new({by: "day"}, period: month, default: "week").query).to eq(by: "day")
    expect(described_class.new({}, period: week, default: "week").by).to eq("day")
  end

  it "falls back to days, which keep URLs clean" do
    days_by = described_class.new({by: "fortnight"})

    expect([days_by.by, days_by.query]).to eq(["day", {}])
  end

  describe "for the period's length" do
    def period(days)
      Period.new({
        from: "2025-01-01",
        to: (Date.new(2025, 1, 1) + days - 1).iso8601
      })
    end

    it "offers only the buckets the period is longer than" do
      expect(described_class.allowed(period(1))).to eq(%w[day])
      expect(described_class.allowed(period(7))).to eq(%w[day])
      expect(described_class.allowed(period(28))).to eq(%w[day week])
      expect(described_class.allowed(period(90))).to eq(%w[day week month])
      expect(described_class.allowed(period(486))).to eq(%w[day week month year])
    end

    it "starts from the least the figures come in" do
      expect([7, 28, 90].map do |days|
        described_class.allowed(period(days), least: "week")
      end).to eq([%w[week], %w[week], %w[week month]])
      expect(described_class.clamp("day", period(28), least: "week")).to eq("week")
      expect(described_class.options(period(28), least: "week")).to eq([])
      expect(described_class.options(period(90), least: "week")).to eq([%w[Week week], %w[Month month]])
    end

    it "offers no choice where only days are left" do
      expect(described_class.options(period(1))).to eq([])
      expect(described_class.options(period(28))).to eq([%w[Day day], %w[Week week]])
    end

    it "reads a bucket the period is too short for as days" do
      expect(described_class.new({by: "year"}, period: period(7)).by).to eq("day")
      expect(described_class.new({by: "year"}, period: period(28)).by).to eq("day")
    end

    it "opens on a wider bucket the longer the period, keeping another one picked in the URL" do
      expect([1, 31, 32, 184, 185, 486].map do |days|
        described_class.new({}, period: period(days)).by
      end).to eq(%w[day day week week month month])
      expect(described_class.new({}, period: period(365)).query).to eq({})
      expect(described_class.new({by: "day"}, period: period(365)).query).to eq(by: "day")
      expect(described_class.opening(period(28), least: "week")).to eq("week")
    end

    it "counts only the days a source has figures for" do
      year = Period.new({from: "2026-01-01", to: "2026-12-26"})
      since = described_class::NEW_SOURCES_SINCE

      expect(described_class.opening(year)).to eq("month")
      expect(described_class.opening(year, since: since)).to eq("day")
      expect(described_class.new({by: "month"}, period: year, since: since).query).to eq(by: "month")
      expect(described_class.opening(
        Period.new({
          from: "2026-01-01",
          to: "2027-03-31"
        }),
        since: since
      )).to eq("week")
      expect(described_class.opening(
        Period.new({
          from: "2026-01-01",
          to: "2026-11-30"
        }),
        since: since
      )).to eq("month")
    end

    it "follows the period's length on a dashboard left on automatic" do
      expect([28, 90, 365].map do |days|
        described_class.new({}, period: period(days), default: "automatic").by
      end).to eq(%w[day week month])
    end

    it "reads its own param, and leaves the default out of the URL" do
      by = ->(params, days) {
        described_class.new(params, period: period(days), param: :sends_by)
      }

      expect(by.({by: "week"}, 28).by).to eq("day")
      expect(by.({sends_by: "week"}, 28).query).to eq(sends_by: "week")
      expect(by.({sends_by: "day"}, 28).query).to eq({})
    end
  end
end
