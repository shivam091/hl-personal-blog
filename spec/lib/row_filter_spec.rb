# encoding: UTF-8

require "rails_helper"

RSpec.describe RowFilter do
  let(:columns) do
    [
      RowFilter::Column.new(field: :query, label: "Query", kind: :text),
      RowFilter::Column.new(
        field: :country,
        label: "Country",
        kind: :text,
        candidates: -> { %w[IN ID FR] },
        names: ->(code) { [code, *CountryCodes.names(code)] }
      ),
      RowFilter::Column.new(
        field: :clicks,
        label: "Clicks",
        kind: :number,
        format: :count
      ),
      RowFilter::Column.new(
        field: :ctr,
        label: "CTR",
        kind: :number,
        format: :percent
      ),
      RowFilter::Column.new(
        field: :position,
        label: "Average position",
        kind: :number,
        format: :position
      )
    ]
  end

  def filter(params)
    described_class.new(
      ActionController::Parameters.new(params),
      columns: columns
    )
  end

  it "reads a condition per column typed in, with each kind's first operator by default" do
    row_filter = filter(row_query: " css ", row_clicks: "5", row_ctr: "4.7%", row_ctr_op: "eq", row_position: "")

    expect(row_filter.conditions.map(&:chip)).to eq(["Query contains “css”", "Clicks > 5", "CTR = 4.7%"])
    expect(row_filter).to be_any
  end

  it "drops a figure that isn't a number and an operator it doesn't know" do
    row_filter = filter(row_clicks: "many", row_query: "css", row_query_op: "gt")

    expect(row_filter.conditions.map(&:chip)).to eq(["Query contains “css”"])
  end

  it "keeps itself in the URL without the default operators, and clears one column's filter at a time" do
    row_filter = filter(row_query: "css", row_query_op: "excludes", row_clicks: "5", row_clicks_op: "gt")

    expect(row_filter.query).to eq({
      "row_query" => "css",
      "row_query_op" => "excludes",
      "row_clicks" => "5"
    })
    expect(row_filter.removal(columns.first)).to eq({
      "row_query" => nil,
      "row_query_op" => nil
    })
  end

  it "matches text anywhere, nowhere or exactly, ignoring case" do
    expect(filter(row_query: "C+").selector).to eq({"query" => /C\+/i})
    expect(filter(row_query: "css", row_query_op: "excludes").selector).to eq({"query" => {"$not" => /css/i}})
    expect(filter(row_query: "css", row_query_op: "is").selector).to eq({"query" => /\Acss\z/i})
  end

  it "finds a stored code by any name it's known by" do
    expect(filter(row_country: "ind").selector).to eq({"country" => {"$in" => %w[IN ID]}})
    expect(filter(row_country: "india", row_country_op: "excludes").selector).to eq({"country" => {"$nin" => %w[IN]}})
  end

  it "matches a figure worked out when shown by its expression, leaving out rows it can't be worked out for" do
    ratio = {"$divide" => ["$clicks", "$impressions"]}
    worked_out = described_class.new(
      ActionController::Parameters.new(
        row_ctr: "10",
        row_ctr_op: "lt",
        row_clicks: "1"
      ),
      columns: [
        RowFilter::Column.new(
          field: :clicks,
          label: "Clicks",
          kind: :number,
          format: :count
        ),
        RowFilter::Column.new(
          field: :ctr,
          label: "CTR",
          kind: :number,
          format: :percent,
          expression: ratio
        )
      ]
    )

    selector = worked_out.selector
    expect(selector["clicks"]).to eq({"$gte" => 1.5})
    expect(selector["$expr"]["$and"].first).to eq({"$ne" => [ratio, nil]})
    expect(selector["$expr"]["$and"].second["$lt"].last).to be_within(1e-9).of(0.0995)
  end

  it "judges a figure as the table rounds it, CTR in percent" do
    expect(filter(row_clicks: "5").selector).to eq({"clicks" => {"$gte" => 5.5}})
    expect(filter(row_clicks: "5", row_clicks_op: "lt").selector).to eq({"clicks" => {"$lt" => 4.5}})

    ctr = filter(row_ctr: "4.7", row_ctr_op: "eq").selector.fetch("ctr")
    expect(ctr["$gte"]).to be_within(1e-9).of(0.0465)
    expect(ctr["$lt"]).to be_within(1e-9).of(0.0475)

    position = filter(row_position: "10", row_position_op: "lt").selector.fetch("position")
    expect(position["$lt"]).to be_within(1e-9).of(9.95)
  end
end
