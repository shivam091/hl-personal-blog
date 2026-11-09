# encoding: UTF-8

require "rails_helper"

RSpec.describe ListLayout do
  let(:definition) do
    {
      label: "Pages",
      route: "messages",
      sort: "url",
      columns: {
        url: {label: "URL", sort: "asc", required: true},
        last_modified_at: {label: "Last modified", sort: "desc"},
        indexed: {label: "Indexed", sort: "desc"},
        notes: {label: "Notes"}
      }
    }
  end

  # Its own list, so these don't hang on which real lists exist; settings
  # are only saved for a screen ScreenLayout knows.
  before {
    allow(ScreenLayout).to receive(:keys).and_wrap_original { |original|
      original.call + %w[pages]
    }
  }

  def layout(setting = nil)
    ListLayout.new("pages", definition, setting)
  end

  def keys(columns)
    columns.map(&:key)
  end

  it "follows the file's order and sort until customized" do
    expect(keys(layout.visible_columns)).to eq(%w[url last_modified_at indexed notes])
    expect(layout.default_sort).to eq(%w[url asc])
    expect(keys(layout.sortable_columns)).to eq(%w[url last_modified_at indexed])
    expect(layout).not_to be_customized
  end

  it "lays a saved order, hidden columns, sort and page size over the file" do
    setting = ScreenSetting.new(
      screen: "pages",
      order: %w[indexed url last_modified_at notes],
      hidden: %w[notes],
      sort: "indexed",
      direction: "asc",
      per_page: 100
    )

    expect(keys(layout(setting).visible_columns)).to eq(%w[indexed url last_modified_at])
    expect(keys(layout(setting).hidden_columns)).to eq(%w[notes])
    expect(layout(setting).default_sort).to eq(%w[indexed asc])
    expect(layout(setting).default_per_page).to eq(100)
  end

  it "pages by the file's page size until one is saved, and doesn't store it as a choice" do
    definition[:per_page] = 100
    expect(layout.default_per_page).to eq(100)
    expect(layout(ScreenSetting.new(screen: "pages", per_page: 50)).default_per_page).to eq(50)

    layout.save(shown: %w[url last_modified_at indexed notes], hidden: [], sort: "url", direction: "asc", per_page: "100")
    expect(ScreenSetting.count).to eq(0)
  end

  it "has no sort or page size to store for a list shown whole in one order" do
    definition[:paged] = false
    definition[:columns].each_value { |column| column.delete(:sort) }
    expect(layout).not_to be_sortable
    expect(layout).not_to be_paged

    layout.save(shown: %w[url last_modified_at indexed notes], hidden: [])
    expect(ScreenSetting.count).to eq(0)
  end

  it "numbers rows unless the file says not to, and doesn't store the file's choice" do
    expect(layout).to be_row_numbers

    definition[:row_numbers] = false
    expect(layout).not_to be_row_numbers
    expect(layout(ScreenSetting.new(screen: "pages", row_numbers: true))).to be_row_numbers

    layout.save(shown: %w[url last_modified_at indexed notes], hidden: [], sort: "url", direction: "asc", per_page: "25", row_numbers: "0")
    expect(ScreenSetting.count).to eq(0)
  end

  it "survives columns being added to or dropped from the file since saving" do
    setting = ScreenSetting.new(
      screen: "pages",
      order: %w[gone indexed url],
      hidden: %w[gone],
      sort: "gone"
    )

    expect(keys(layout(setting).visible_columns)).to eq(%w[indexed url last_modified_at notes])
    expect(layout(setting).default_sort).to eq(%w[url asc])
  end

  it "never hides a required column" do
    setting = ScreenSetting.new(screen: "pages", hidden: %w[url indexed])

    expect(keys(layout(setting).visible_columns)).to eq(%w[url last_modified_at notes])
  end

  describe "#save" do
    it "keeps only known columns, sorts and page sizes" do
      saved = layout
      saved.save(shown: %w[indexed url $where], hidden: %w[last_modified_at url], sort: "notes", direction: "up", per_page: "7")

      setting = ScreenSetting.find_by(screen: "pages")
      expect(setting.order).to eq(%w[indexed url last_modified_at notes])
      expect(setting.hidden).to eq(%w[last_modified_at])
      expect([setting.sort, setting.direction, setting.per_page]).to eq([nil, nil, nil])
      expect(keys(saved.visible_columns)).to eq(%w[indexed url notes])
    end

    it "stores nothing when the choice is the file's own default" do
      ScreenSetting.create!(screen: "pages", hidden: %w[notes])
      saved = ListLayout.new("pages", definition, ScreenSetting.first)

      saved.save(shown: %w[url last_modified_at indexed notes], hidden: [], sort: "url", direction: "asc", per_page: "25")

      expect(ScreenSetting.count).to eq(0)
      expect(saved).not_to be_customized
    end
  end

  it "leaves each of a report's tabs its own sort until one is chosen, whatever else is saved" do
    report = ListLayout.find("search_console_performance")
    file_order = keys(report.columns)
    expect(report.default_sort).to be_nil

    report.save(shown: %w[breakdown clicks impressions position], hidden: %w[ctr], sort: "", direction: "desc")
    expect(ListLayout.find("search_console_performance")).to have_attributes(customized?: true, default_sort: nil)

    report.save(shown: file_order, sort: "clicks", direction: "desc")
    expect(ListLayout.find("search_console_performance").default_sort).to eq(%w[clicks desc])

    report.save(shown: file_order, sort: "", direction: "desc", per_page: "25")
    expect(ScreenSetting.count).to eq(0)
  end

  it "defines every list against a real route, with a sortable default" do
    ListLayout.all.each do |list|
      expect(Rails.application.routes.url_helpers).to respond_to(:"#{list.route}_path"), "no route named #{list.route}"
      if list.sortable? && !list.tabbed?
        expect(list.sortable_columns.map(&:key)).to include(list.default_sort.first)
      end
      expect(list.columns.select(&:required)).to be_present, "#{list.key} has no required column"
    end
  end
end
