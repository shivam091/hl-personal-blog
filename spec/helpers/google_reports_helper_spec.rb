# encoding: UTF-8

require "rails_helper"

RSpec.describe GoogleReportsHelper, type: :helper do
  before { helper.extend(ApplicationHelper, IconHelper, ViewClassesHelper) }

  # So the links don't depend on whatever the local credentials hold (CI has none).
  def configure(search_console_site: nil, recaptcha_site: nil)
    allow(Rails.application.credentials).to receive(:dig).and_call_original
    allow(Rails.application.credentials).to receive(:dig).with(:google, :search_console_site) { search_console_site }
    allow(Rails.application.credentials).to receive(:dig).with(:recaptcha, :admin_site_id) { recaptcha_site }
  end

  it "opens each Search Console report for the configured property" do
    configure(search_console_site: "sc-domain:example.com")

    expect(helper.search_console_url("sitemaps")).to eq("https://search.google.com/search-console/sitemaps?resource_id=sc-domain%3Aexample.com")
    expect(helper.search_console_performance_url("web")).to eq("https://search.google.com/search-console/performance/search-analytics?resource_id=sc-domain%3Aexample.com")
    expect(helper.search_console_performance_url("googleNews")).to eq("https://search.google.com/search-console/performance/google-news?resource_id=sc-domain%3Aexample.com")
    expect(helper.search_console_performance_url(nil)).to end_with("/performance/search-analytics?resource_id=sc-domain%3Aexample.com")
  end

  it "offers no Search Console link, and so no button, until a property is configured" do
    configure

    expect(helper.search_console_url("sitemaps")).to be_nil
    expect(helper.open_in_button("Open in Search Console", helper.search_console_url("sitemaps"))).to be_nil
  end

  it "opens the reCAPTCHA site once its number is configured, or the list of sites until then" do
    configure
    expect(helper.recaptcha_admin_url).to eq("https://www.google.com/recaptcha/admin")

    configure(recaptcha_site: "123456")
    expect(helper.recaptcha_admin_url).to eq("https://www.google.com/recaptcha/admin/site/123456")
  end

  it "opens the link in a new tab" do
    link = Nokogiri::HTML5.fragment(helper.open_in_button("Open in Search Console", "https://search.google.com/search-console")).at_css("a")

    expect(link.text.squish).to eq("Open in Search Console")
    expect(link.attributes.transform_values(&:value).slice("href", "target", "rel"))
      .to eq({"href" => "https://search.google.com/search-console", "target" => "_blank", "rel" => "noopener"})
  end
end
