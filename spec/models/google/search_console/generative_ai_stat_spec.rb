# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::GenerativeAiStat do
  # So each example needn't write a spreadsheet.
  let(:workbook_class) do
    Struct.new(:search_type, :daily, keyword_init: true) do
      def from = daily.keys.min
      def to = daily.keys.max
    end
  end

  def week(search_type, impressions: 5, clicks: 1, from: Date.new(2026, 10, 1), days: 7)
    workbook_class.new(search_type: search_type, daily: (from..from + days - 1).to_h { |date| [date, [impressions, clicks]] })
  end

  it "keeps each search type's days apart, replacing only that type's" do
    described_class.record(week("Web (text-based)"))
    described_class.record(week("Web (multimodal)", impressions: 2))
    described_class.record(week("Web (multimodal)", impressions: 3))

    expect(described_class.where(search_type: "Web (text-based)").pluck(:impressions).uniq).to eq([5])
    expect(described_class.where(search_type: "Web (multimodal)").pluck(:impressions).uniq).to eq([3])
    expect(described_class.count).to eq(14)
  end

  # So the last processed export is always the one read.
  it "removes days an earlier upload of the type covered and this one doesn't" do
    described_class.record(week("Web (text-based)", from: Date.new(2026, 12, 10)))
    described_class.record(week("Web (multimodal)", from: Date.new(2026, 12, 10)))

    recorded = described_class.record(week("Web (text-based)", impressions: 6, from: Date.new(2026, 12, 13)))

    expect([recorded.created, recorded.updated, recorded.removed]).to eq([3, 4, 3])
    expect(described_class.where(search_type: "Web (text-based)").order(date: :asc).pluck(:date).minmax)
      .to eq([Date.new(2026, 12, 13), Date.new(2026, 12, 19)])
    expect(described_class.where(search_type: "Web (multimodal)").count).to eq(7)
  end

  it "keeps the old domain's days, which the new one's exports never have" do
    described_class.record(week("Web (text-based)", from: Date.new(2026, 11, 20)))

    recorded = described_class.record(week("Web (text-based)", from: Date.new(2026, 12, 5)))

    expect([recorded.created, recorded.removed, described_class.count]).to eq([7, 0, 14])
  end

  # So starting on multimodal doesn't change what every other report reads.
  it "lists text-based first, however many days another type has" do
    described_class.record(week("Web (text-based)"))
    described_class.record(week("Web (multimodal)", from: Date.new(2026, 9, 1), days: 14))
    described_class.record(week("Discover"))

    expect(described_class.search_types).to eq(["Web (text-based)", "Web (multimodal)", "Discover"])
  end

  describe ".duplicate_of" do
    before { described_class.record(week("Web (text-based)")) }

    it "names the type already holding an export's exact figures for every day" do
      expect(described_class.duplicate_of(week("Web (multimodal)"))).to eq("Web (text-based)")
      # Its clicks are unknown rather than different, so it still matches.
      expect(described_class.duplicate_of(week("Web (multimodal)", clicks: nil))).to eq("Web (text-based)")
    end

    it "finds none where any day differs, the export is its own type's, or too short to tell" do
      differs = week("Web (multimodal)").tap { |book| book.daily[Date.new(2026, 10, 3)] = [6, 1] }

      expect(described_class.duplicate_of(differs)).to be_nil
      expect(described_class.duplicate_of(week("Web (multimodal)", clicks: 2))).to be_nil
      expect(described_class.duplicate_of(week("Web (text-based)"))).to be_nil
      expect(described_class.duplicate_of(workbook_class.new(search_type: "Web (multimodal)", daily: week("x").daily.first(6).to_h))).to be_nil
      expect(described_class.duplicate_of(week("Web (multimodal)", from: Date.new(2026, 10, 2)))).to be_nil
    end
  end
end
