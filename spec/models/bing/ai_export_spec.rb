# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::AiExport do
  def export(csv, name = "export.csv")
    file = Tempfile.new(["ai", File.extname(name)])
    file.write(csv)
    file.close
    described_class.new(file.path, name)
  ensure
    file&.unlink
  end

  it "reads the daily export past a title row, with any way of writing a date or a count" do
    parsed = export("AI Performance,,\nDate,Citations,Cited pages\n2026-12-01,12,3\n2026-12-02,\"1,204\",5\n12/03/2026,7,\n")

    expect(parsed.kind).to eq("days")
    expect(parsed.rows).to eq([
      {date: Date.new(2026, 12, 1), citations: 12, cited_pages: 3},
      {date: Date.new(2026, 12, 2), citations: 1204, cited_pages: 5},
      {date: Date.new(2026, 12, 3), citations: 7, cited_pages: nil}
    ])
    expect([parsed.from, parsed.to]).to eq([Date.new(2026, 12, 1), Date.new(2026, 12, 3)])
  end

  it "reads the pages export" do
    parsed = export("Page URL,Citations\nhttps://blog.example.com/a,40\n")

    expect(parsed.kind).to eq("pages")
    expect(parsed.rows).to eq([
      {label: "https://blog.example.com/a", citations: 40}
    ])
  end

  it "reads the grounding queries export, with its optional columns and a byte order mark" do
    parsed = export("\uFEFFGrounding Query,Citations,Intent,Topic,Citation Share\ncss layers,9,Informational,CSS,12.5%\nsvg,4,,,0.04\n")

    expect(parsed.kind).to eq("queries")
    expect(parsed.rows).to eq([
      {
        label: "css layers",
        citations: 9,
        intent: "Informational",
        topic: "CSS",
        citation_share: 0.125
      },
      {
        label: "svg",
        citations: 4,
        intent: nil,
        topic: nil,
        citation_share: 0.04
      }
    ])
  end

  it "refuses a file with no citations column" do
    expect { export("Name,Count\na,1\n") }.to raise_error(described_class::Error, /no column counts citations/)
  end

  it "names the columns when it can't tell which export a file is" do
    expect { export("Citations,Other\n3,x\n") }.to raise_error(described_class::Error, /\(Citations, Other\)/)
  end

  it "refuses an export with no rows" do
    expect { export("Date,Citations\n") }.to raise_error(described_class::Error, "The daily export has no rows in it.")
  end
end
