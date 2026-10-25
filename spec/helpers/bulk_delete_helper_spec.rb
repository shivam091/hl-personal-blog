# encoding: UTF-8

require "rails_helper"

RSpec.describe BulkDeleteHelper, type: :helper do
  it "wraps a list in the bulk-delete form, named for its records" do
    list = Nokogiri::HTML5.fragment(helper.bulk_delete_list("/logs/selected", one: "log", many: "logs") do
      "rows"
    end)
    wrapper = list.at_css("[data-controller='bulk-select']")

    expect(wrapper["data-bulk-select-many-value"]).to eq("logs")
    expect(wrapper.at_css("form#bulk-delete")["data-turbo-confirm"]).to eq("Delete the selected logs? This can't be undone.")
    expect(wrapper.at_css("[data-bulk-select-target='count']").text).to eq("No logs selected")
    expect(wrapper.text).to end_with("rows")
  end

  it "names a row's record the same way for its checkbox and its delete button" do
    record = Struct.new(:id).new("abc")
    cell = Nokogiri::HTML5.fragment(helper.select_row_cell(record, "the log for GET /")).at_css("input")
    button = Nokogiri::HTML5.fragment(helper.row_delete_button("/logs/abc", "the log for GET /"))

    expect(cell.attributes.transform_values(&:value)).to include(
      "value" => "abc",
      "form" => "bulk-delete",
      "aria-label" => "Select the log for GET /"
    )
    expect(button.at_css("button")["aria-label"]).to eq("Delete the log for GET /")
    expect(button.at_css("form")["data-turbo-confirm"]).to eq("Delete the log for GET /? This can't be undone.")
  end
end
