# encoding: UTF-8

require "rails_helper"

RSpec.describe "Navigation", type: :request do
  it "points every entry in config/navigation.yml at a real route" do
    routes = NavigationHelper.flat_entries.map { |link| link[:route] }

    routes.each do |route|
      expect(Rails.application.routes.url_helpers).to respond_to(:"#{route}_path"), "no route named #{route}"
    end
  end

  describe "breadcrumbs" do
    def crumbs
      Nokogiri::HTML5(response.body).css("nav[aria-label=Breadcrumb] li").map do |crumb|
        crumb.text.squish
      end
    end

    def current
      Nokogiri::HTML5(response.body).at_css("nav[aria-label=Breadcrumb] [aria-current=page]")&.text&.squish
    end

    it "traces the menus to the current page, with none on the dashboard" do
      get reports_content_path
      expect(crumbs).to eq(%w[Dashboard Reports Content])
      expect(current).to eq("Content")

      get mixpanel_sessions_path
      expect(crumbs).to eq(["Dashboard", "Mixpanel", "Sessions"])

      get root_path
      expect(crumbs).to be_empty
    end

    # Mixpanel is one link whose path prefixes its quota and usage pages, which sit under Monitoring instead.
    it "marks only the Mixpanel link on its tabs, and only Monitoring's quota or usage on theirs" do
      marked = -> {
        Nokogiri::HTML5(response.body).css("a[aria-current=page]").map do |link|
          link["href"]
        end.uniq
      }

      get mixpanel_sessions_path
      expect(marked.()).to include(mixpanel_overview_path)
      expect(marked.()).not_to include(mixpanel_quota_path, mixpanel_usage_path, reports_mixpanel_insights_path)

      get mixpanel_quota_path
      expect(crumbs).to eq(["Dashboard", "Monitoring", "Mixpanel", "Quota"])
      expect(marked.()).to include(mixpanel_quota_path)
      expect(marked.()).not_to include(mixpanel_overview_path, mixpanel_usage_path)

      get mixpanel_usage_path
      expect(crumbs).to eq(["Dashboard", "Monitoring", "Mixpanel", "Usage"])
      expect(marked.()).not_to include(mixpanel_overview_path, mixpanel_quota_path)

      get reports_mixpanel_insights_path
      expect(marked.()).to include(reports_mixpanel_insights_path)
      expect(marked.()).not_to include(mixpanel_overview_path)
    end

    it "ends on a report's tab, linking back to the report, the first tab included" do
      get google_search_console_performance_breakdown_path("query-pages")
      expect(crumbs).to eq(["Dashboard", "Google", "Search Console", "Performance", "Queries + pages"])
      expect(current).to eq("Queries + pages")
      expect(Nokogiri::HTML5(response.body).at_css("nav[aria-label=Breadcrumb] a[href='#{google_search_console_performance_path}']")).to be_present

      get google_search_console_performance_path
      expect(crumbs).to eq(["Dashboard", "Google", "Search Console", "Performance", "Pages"])
    end

    it "names a list's chosen filter tab, but not All" do
      get feed_entries_path(type: "post")
      expect(crumbs).to eq(["Dashboard", "Blog", "Feed entries", "Posts"])

      get feed_entries_path
      expect(crumbs).to eq(["Dashboard", "Blog", "Feed entries"])
    end

    it "ends on a record's own name, whichever name its section has in the title" do
      get mixpanel_event_path("page_viewed")

      expect(crumbs).to eq(["Dashboard", "Mixpanel", "Events", "page_viewed"])
    end

    it "links back to the list from a record's own page, ending on the record" do
      PageView.collection.insert_one("_id" => "/post/a", "slug" => "/post/a")

      get page_view_path("/post/a")

      expect(crumbs).to eq(["Dashboard", "Blog", "Page views", "/post/a"])
      expect(Nokogiri::HTML5(response.body).at_css("nav[aria-label=Breadcrumb] a[href='#{page_views_path}']")).to be_present
      expect(current).to eq("/post/a")
    end
  end

  describe "on a phone" do
    def page
      Nokogiri::HTML5(response.body)
    end

    before { get reports_content_path }

    it "folds the menus behind a button that controls a hidden panel" do
      button = page.at_css("nav[aria-label=Main] button[aria-controls=mobile-nav]")
      expect(button["aria-expanded"]).to eq("false")
      expect(button["aria-label"]).to eq("Menu")
      expect(page.at_css("#mobile-nav")["hidden"]).not_to be_nil
    end

    it "says where you are and opens only the current page's section" do
      expect(page.at_css("nav[aria-label=Main] p[class~='min-[75rem]:hidden']").text.squish).to eq("Reports › Content")
      open = page.css("#mobile-nav details[open] summary").map do |summary|
        summary.text.squish
      end
      expect(open).to eq(["Reports"])
      expect(page.css("#mobile-nav details").map { |details| details["name"] }.uniq).to eq(["mobile-nav-section"])
      expect(page.at_css("#mobile-nav a[aria-current=page]").text.squish).to eq("Content")
    end

    it "doesn't mark a page current on another whose path merely starts with its own" do
      get reports_content_decay_path
      expect(page.css("#mobile-nav a[aria-current=page], .hidden[class~='min-[75rem]:flex'] a[aria-current=page]").map do |link|
        link.text.squish
      end.uniq)
        .to eq(["Content decay"])
    end

    it "names every menu a submenu's page is under" do
      get google_search_console_sitemaps_path
      expect(page.at_css("nav[aria-label=Main] p[class~='min-[75rem]:hidden']").text.squish).to eq("Google › Search Console › Sitemaps")
    end

    it "lists a submenu's pages under its heading and offers sign out" do
      google = page.css("#mobile-nav details").find do |details|
        details.at_css("summary").text.squish == "Google"
      end
      search_console = google.css("ul[aria-label]").find do |list|
        list["aria-label"] == "Search Console"
      end
      expect(search_console.css("a").map { |link| link.text.squish }).to include("Performance", "Sitemaps")
      expect(page.at_css("#mobile-nav form[action='#{session_path}'] button").text.squish).to eq("Sign out")
    end
  end
end
