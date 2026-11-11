# encoding: UTF-8

require "rails_helper"

RSpec.describe Google::SearchConsole::GenerativeAiWorkbook do
  def workbook(tabs = GenerativeAiExport::DEFAULT_TABS)
    described_class.new(generative_ai_export(tabs).path)
  end

  def with(tab, rows)
    GenerativeAiExport::DEFAULT_TABS.merge(tab => rows)
  end

  it "reads each tab Search Console exports as impressions and clicks, with the days it covers and its search type" do
    book = workbook

    expect(book.daily).to eq(Date.new(2026, 10, 1) => [3, 1], Date.new(2026, 10, 2) => [5, 1])
    expect([book.from, book.to, book.search_type]).to eq([Date.new(2026, 10, 1), Date.new(2026, 10, 2), "Web (text-based)"])
    expect(book.pages).to eq([["https://example.com/post/grid", 6, 2], ["https://example.com/", 4, 0]])
    expect(book.countries).to eq([["India", 6, 1], ["United States", 2, 1]])
    expect(book.devices).to eq([["Desktop", 7, 2], ["Mobile", 1, 0]])
  end

  # So an export made before then can still be uploaded.
  it "reads an export from before Google counted clicks, with none rather than zero clicks" do
    book = workbook(GenerativeAiExport::IMPRESSIONS_ONLY_TABS)

    expect(book.daily).to eq(Date.new(2026, 10, 1) => [3, nil], Date.new(2026, 10, 2) => [5, nil])
    expect(book.pages).to eq([["https://example.com/post/grid", 6, nil], ["https://example.com/", 4, nil]])
  end

  it "finds impressions and clicks by heading, wherever Google puts them" do
    book = workbook(with("Devices", [["Device", "CTR", "Impressions", "Clicks"], ["Desktop", 0.5, 4, 2]]))

    expect(book.devices).to eq([["Desktop", 4, 2]])
  end

  it "reads Google's withheld figures as zero and skips blank rows" do
    book = workbook(with(
      "Chart",
      [["Date", "Clicks", "Impressions", "CTR"], ["2026-10-01", "~", "~", "~"], ["2026-10-02", "-", "-", "-"],
        ["", "", "", ""], ["2026-10-03", "12", "1,204", "0.01"]]
    ))

    expect(book.daily.values).to eq([[0, 0], [0, 0], [1204, 12]])
  end

  # Web is split into text-based and multimodal, so a guess could keep one's
  # figures under the other.
  it "turns away an export that doesn't name its search type" do
    expect { workbook(GenerativeAiExport::DEFAULT_TABS.except("Filters")) }.to raise_error(described_class::Error, /doesn't say which search type/)
    expect {
      workbook(with("Filters", [["Filter", "Value"], ["Date", "Last 28 days"]]))
    }.to raise_error(described_class::Error, /doesn't say which search type/)
  end

  it "reads a multimodal export as its own search type" do
    expect(workbook(with("Filters", [["Filter", "Value"], ["Search type", "Web (multimodal)"]])).search_type).to eq("Web (multimodal)")
  end

  it "turns away a file that isn't the export, naming what's wrong" do
    expect {
      workbook(GenerativeAiExport::DEFAULT_TABS.except("Pages", "Devices"))
    }
      .to raise_error(described_class::Error, /no Pages and Devices tabs/)
    expect { workbook(with("Countries", [["Region", "Clicks"]])) }
      .to raise_error(described_class::Error, /Countries tab should start with a Country column and have an Impressions one, but has Region and Clicks/)
    expect { workbook(with("Countries", [["Country", "Clicks", "CTR"]])) }
      .to raise_error(described_class::Error, /Countries tab should start with a Country column and have an Impressions one/)
    expect {
      workbook(with("Chart", [["Date", "Clicks", "Impressions", "CTR"]]))
    }.to raise_error(described_class::Error, /no days/)
    expect {
      workbook(with("Chart", [["Date", "Clicks", "Impressions", "CTR"], ["yesterday", 0, 1, 0]]))
    }
      .to raise_error(described_class::Error, /"yesterday" for a date/)
    expect {
      workbook(with("Pages", [["Top pages", "Clicks", "Impressions", "CTR"], ["/", 0, "lots", 0]]))
    }
      .to raise_error(described_class::Error, /Row 2 of the Pages tab has "lots" for impressions/)
    expect {
      workbook(with("Pages", [["Top pages", "Clicks", "Impressions", "CTR"], ["/", -3, 4, 0]]))
    }
      .to raise_error(described_class::Error, /Row 2 of the Pages tab has -3.0 for clicks/)
  end

  it "turns away an export filtered to part of the site, since its figures aren't the whole site's" do
    filtered = with("Filters", [["Filter", "Value"], ["Search type", "Web (text-based)"], ["Country", "India"], ["Date", "Last 28 days"]])

    expect { workbook(filtered) }.to raise_error(described_class::Error, /filtered by Country/)
  end

  it "turns away a file that isn't a spreadsheet at all" do
    file = Tempfile.new(["notes", ".xlsx"]).tap do |notes|
      notes.write("just text") && notes.close
    end

    expect { described_class.new(file.path) }.to raise_error(described_class::Error, /couldn't be read as a spreadsheet/)
  end
end
