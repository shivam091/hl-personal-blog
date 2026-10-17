# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::GenerativeAiRow do
  # What replace reads of a GenerativeAiWorkbook, without writing a spreadsheet for each.
  let(:workbook_class) { Struct.new(:search_type, :from, :to, :pages, :countries, :devices, keyword_init: true) }

  def workbook(from, to, pages: {"https://example.com/" => 4}, search_type: "Web")
    workbook_class.new(search_type: search_type, from: Date.parse(from), to: Date.parse(to), pages: pages,
      countries: {"India" => 2}, devices: {"Mobile" => 1})
  end

  def ranges(search_type = "Web")
    described_class.uploads(search_type).map { |upload| [upload.from.iso8601, upload.to.iso8601] }
  end

  it "keeps each upload's rows, replacing only an upload of the same days" do
    described_class.replace(workbook("2026-08-01", "2026-10-31"))
    described_class.replace(workbook("2026-09-01", "2026-11-30"))
    described_class.replace(workbook("2026-09-01", "2026-11-30", pages: {"https://example.com/post/grid" => 9}))

    expect(ranges).to eq([["2026-09-01", "2026-11-30"], ["2026-08-01", "2026-10-31"]])
    expect(described_class.uploads("Web").map(&:rows)).to eq([3, 3])
    expect(described_class.of(described_class.latest("Web")).where(breakdown: "pages").pluck(:label)).to eq(["https://example.com/post/grid"])
  end

  # Uploads days apart cover nearly the same days, so they'd show no change.
  it "keeps the newest upload of each of the three latest months" do
    %w[2026-08-31 2026-09-28 2026-10-05 2026-10-30 2026-11-03 2026-11-24].each do |to|
      described_class.replace(workbook((Date.parse(to) - 90).iso8601, to))
    end

    expect(ranges.map(&:last)).to eq(%w[2026-11-24 2026-10-30 2026-09-28])
    expect(described_class.count).to eq(9)
  end

  it "keeps search types apart" do
    described_class.replace(workbook("2026-09-01", "2026-09-30"))
    %w[2026-08-31 2026-10-31 2026-11-30 2026-12-31].each do |to|
      described_class.replace(workbook("2026-08-01", to, search_type: "Discover"))
    end

    expect(ranges).to eq([["2026-09-01", "2026-09-30"]])
    expect(ranges("Discover").size).to eq(3)
  end

  # So an older export uploaded to fill in history doesn't take over every report.
  it "takes the upload reaching furthest as the latest, whenever it came in" do
    described_class.replace(workbook("2026-09-01", "2026-11-24"))
    described_class.replace(workbook("2026-08-01", "2026-10-25"))

    expect(described_class.latest("Web").range).to eq(Date.new(2026, 9, 1)..Date.new(2026, 11, 24))
    expect(described_class.latest("Discover")).to be_nil
  end
end
