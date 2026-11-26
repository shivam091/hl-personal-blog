# encoding: UTF-8

require "rails_helper"

RSpec.describe Bing::BreakdownExport do
  def export(csv, name = "export.csv")
    file = Tempfile.new(["breakdown", ".csv"])
    file.write(csv)
    file.close
    described_class.new(file.path, name)
  ensure
    file&.unlink
  end

  it "reads the country export past its byte order mark, with no position where Bing writes 0" do
    parsed = export(%(\uFEFF"Country","Impressions","Clicks","CTR","Avg. Position"\n"ww","1,322","20","6.21%","0"\n"us","2","0","0%","0"\n))

    expect(parsed.kind).to eq("countries")
    expect(parsed.rows).to eq([
      {label: "ZZ", impressions: 1322, clicks: 20, position: nil},
      {label: "US", impressions: 2, clicks: 0, position: nil}
    ])
  end

  it "reads the device export, and its date from the filename" do
    parsed = export(%("Device","Impressions","Clicks","CTR","Avg. Position"\n"Mobile","133","2","1.5%","5.19"\n), "blog.example.com_DeviceReport_12_30_2026 (1).csv")

    expect(parsed.kind).to eq("devices")
    expect(parsed.rows).to eq([
      {label: "Mobile", impressions: 133, clicks: 2, position: 5.19}
    ])
    expect(parsed.exported_on).to eq(Date.new(2026, 12, 30))
  end

  it "has no date for a renamed file" do
    expect(export("Device,Impressions,Clicks,Avg. Position\nMobile,1,0,2\n").exported_on).to be_nil
  end

  it "refuses another report, a figure that isn't a count and a file with no rows" do
    expect { export("Page,Citations\n/a,1\n") }.to raise_error(described_class::Error, /has Page and Citations/)
    expect {
      export("Device,Impressions,Clicks,Avg. Position\nMobile,many,0,2\n")
    }.to raise_error(described_class::Error, /row for Mobile has "many"/)
    expect { export("Device,Impressions,Clicks,Avg. Position\n") }.to raise_error(described_class::Error, "The devices export has no rows in it.")
    expect { export("") }.to raise_error(described_class::Error, /no columns/)
  end
end
