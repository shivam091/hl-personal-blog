# encoding: UTF-8

require "rails_helper"

RSpec.describe PageConsent, type: :model do
  let(:period) { Period.new({from: "2026-10-10", to: "2026-10-11"}) }

  def page(slug, by_day, **tallies)
    PageView.collection.insert_one({
      "_id" => slug,
      "slug" => slug,
      "countriesByDay" => by_day.transform_values { {"IN" => it} }
    }.merge(tallies.transform_keys(&:to_s)))
    PageView.find(slug)
  end

  it "names the page's consent states in the period, leaving out states with no views" do
    view = page("/busy", {"2026-10-10" => 100}, consentByDay: {
      "2026-10-10" => {
        "granted" => 50,
        "denied" => 20,
        "pending" => 10,
        "default" => 20
      },
      "2026-10-11" => {"unset" => 5, "granted" => 0},
      "2026-10-01" => {"denied" => 99}
    })

    consent = described_class.new(view, period)

    expect(consent.states).to eq("Granted" => 50, "Denied" => 20, "Pending" => 10, "No banner needed" => 20, "Unknown" => 5)
    expect(consent).to be_any
  end

  it "keeps a view sent before the reader's region was known apart from one the banner was due on" do
    view = page("/slow", {"2026-10-10" => 3}, consentByDay: {
      "2026-10-10" => {"pending" => 1, "unresolved" => 2}
    })

    consent = described_class.new(view, period)

    expect(consent.states).to eq("Pending" => 1, "Region not known" => 2)
  end

  it "has nothing to show for a page without consent data in the period" do
    view = page("/old", {"2026-10-10" => 30}, consentByDay: {"2026-09-01" => {"granted" => 5}})

    consent = described_class.new(view, period)

    expect(consent).not_to be_any
  end
end
