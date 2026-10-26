# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::GenerativeAiRow do
  # What replace reads of a GenerativeAiWorkbook, without writing a spreadsheet for each.
  let(:workbook_class) { Struct.new(:search_type, :from, :to, :pages, :countries, :devices, keyword_init: true) }

  def workbook(from, to, pages: {"https://example.com/" => 4}, search_type: "Web")
    workbook_class.new(search_type: search_type, from: Date.parse(from), to: Date.parse(to), pages: pages,
      countries: {"India" => 2}, devices: {"Mobile" => 1})
  end

  def labels(search_type = "Web")
    described_class.where(search_type: search_type, breakdown: "pages").pluck(:label)
  end

  # So the last file processed is always the one read, even an older export.
  it "keeps only the last upload of a search type, whatever days it covers" do
    described_class.replace(workbook("2026-09-01", "2026-11-30"))
    described_class.replace(workbook("2026-08-01", "2026-10-31", pages: {"https://example.com/post/grid" => 9}))

    expect(labels).to eq(["https://example.com/post/grid"])
    expect(described_class.latest("Web").range).to eq(Date.new(2026, 8, 1)..Date.new(2026, 10, 31))
    expect(described_class.count).to eq(3)
    expect(described_class.latest("Discover")).to be_nil
  end

  it "keeps search types apart" do
    described_class.replace(workbook("2026-09-01", "2026-09-30"))
    described_class.replace(workbook("2026-08-01", "2026-08-31", search_type: "Web (multimodal)", pages: {"https://example.com/post/grid" => 9}))

    expect(labels).to eq(["https://example.com/"])
    expect(labels("Web (multimodal)")).to eq(["https://example.com/post/grid"])
  end

  it "keeps each row's clicks, and none for an export made before Google counted them" do
    described_class.replace(workbook("2026-08-01", "2026-10-31", pages: [["https://example.com/", 4, 1]]))
    expect(described_class.where(breakdown: "pages").pluck(:impressions, :clicks)).to eq([[4, 1]])

    described_class.replace(workbook("2026-09-01", "2026-11-30"))
    expect(described_class.where(breakdown: "pages").pluck(:impressions, :clicks)).to eq([[4, nil]])
  end

  it "keeps a label Google lists twice as one row, added up" do
    described_class.replace(workbook("2026-09-01", "2026-11-30", pages: [["https://example.com/", 4, 1], ["https://example.com/", 2, nil]]))

    expect(described_class.where(breakdown: "pages").pluck(:label, :impressions, :clicks)).to eq([["https://example.com/", 6, 1]])
  end
end
