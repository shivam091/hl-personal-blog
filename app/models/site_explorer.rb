# encoding: UTF-8

require "csv"

# Search Console, Bing and Yandex each judge a page on its own and none
# groups pages by folder, so a whole section going wrong shows in none.
# Joined in Ruby, as the pages and each engine's copies sit in separate
# databases that MongoDB can't join across.
class SiteExplorer
  # Google's alone, as the engine that sends the most readers; the others'
  # say is a column each, so no engine's view is mixed into another's.
  STATUSES = {
    "indexed" => "Indexed",
    "error" => "Error",
    "warning" => "Warning",
    "excluded" => "Excluded",
    "unchecked" => "Not inspected"
  }.freeze

  # Bing's own say, shown beside Google's, since a page Google has indexed
  # can still be one Bing has never fetched. Bing gives no index verdict
  # per page, so being crawled is as near as it gets.
  BING_STATES = {
    "crawled" => "Crawled",
    "not_crawled" => "Not crawled",
    "redirected" => "Redirected",
    "failed" => "Error",
    "refused" => "Couldn't check",
    "unchecked" => "Not checked"
  }.freeze

  YANDEX_STATES = {**Yandex::UrlStatus::STATES, "unchecked" => "Not checked"}.freeze

  NOT_FOUND_FETCHES = %w[NOT_FOUND SOFT_404].freeze
  SERVER_ERROR_FETCHES = %w[SERVER_ERROR ACCESS_DENIED ACCESS_FORBIDDEN].freeze
  ERROR_FETCHES = [*NOT_FOUND_FETCHES, *SERVER_ERROR_FETCHES, "BLOCKED_4XX", "INTERNAL_CRAWL_ERROR", "INVALID_URL"].freeze
  NOINDEX_STATES = %w[BLOCKED_BY_META_TAG BLOCKED_BY_HTTP_HEADER].freeze

  # Bing Site Explorer's filters, less "guidelines issues", which no
  # engine's API reports. A page can go wrong in more than one way, so each
  # filter is a test of its own rather than one label per page.
  ISSUES = {
    "all" => "All URLs",
    "indexed" => "Indexed URLs",
    "not_found" => "Crawling issues: dead links (HTTP 404–410)",
    "server_error" => "Crawling issues: server errors (HTTP 403, 5xx)",
    "robots" => "Blocked by robots.txt",
    "noindex" => "Blocked by a noindex tag",
    "redirecting" => "Redirecting",
    "canonical" => "Another URL chosen as canonical",
    "not_crawled" => "Not crawled by either engine",
    "other" => "Not indexed, for another reason",
    "google_only" => "Indexed by Google, not crawled by Bing",
    "bing_only" => "Crawled by Bing, not indexed by Google",
    "yandex_excluded" => "Indexed by Google, excluded by Yandex",
    "yandex_only" => "In Yandex search, not indexed by Google"
  }.freeze
  # Listed by name, so "other" can tell a page with a known reason apart.
  REASONS = %w[not_found server_error robots noindex redirecting canonical not_crawled].freeze

  CSV_COLUMNS = ["URL", "Google status", "Google verdict", "Google coverage", "Google last crawled", "Bing", "Bing HTTP status", "Bing last crawled",
    "Bing discovered", "Last changed", "Google clicks", "Google impressions", "Google CTR", "Google position", "Bing clicks", "Bing impressions",
    "Bing CTR", "Bing position", "Yandex", "Yandex excluded for", "Yandex last crawled", "Yandex clicks", "Yandex impressions", "Yandex CTR",
    "Yandex position"].freeze

  AI_FIGURES = %i[google_ai_impressions google_ai_clicks bing_ai_citations].freeze

  # As each engine works them out, so the figures match its own reports and
  # a folder's read as its pages' do.
  module SearchFigures
    %w[google bing yandex].each do |engine|
      define_method(:"#{engine}_ctr") do
        impressions = public_send(:"#{engine}_impressions")
        public_send(:"#{engine}_clicks").fdiv(impressions) if impressions.positive?
      end
    end
  end

  class Page
    include SearchFigures

    attr_reader :sitemap_page, :path, :inspection, :bing, :yandex

    def initialize(sitemap_page:, path:, inspection:, bing:, yandex:, google_stats:, bing_stats:, yandex_stats:, ai: {})
      @sitemap_page = sitemap_page
      @path = path
      @inspection = inspection
      @bing = bing
      @yandex = yandex
      @google_stats = google_stats
      @bing_stats = bing_stats
      @yandex_stats = yandex_stats
      @ai = ai
    end

    def url
      sitemap_page.url
    end

    def id
      sitemap_page.id
    end

    def segments
      path.split("/").compact_blank
    end

    def name
      segments.last || "/"
    end

    def folder_path
      segments[0...-1].join("/")
    end

    def google_clicks
      @google_stats&.clicks.to_i
    end

    def google_impressions
      @google_stats&.impressions.to_i
    end

    def bing_clicks
      @bing_stats&.clicks.to_i
    end

    def bing_impressions
      @bing_stats&.impressions.to_i
    end

    def yandex_clicks
      @yandex_stats&.clicks.to_i
    end

    def yandex_impressions
      @yandex_stats&.impressions.to_i
    end

    def google_position
      @google_stats&.position
    end

    def bing_position
      @bing_stats&.position
    end

    def yandex_position
      @yandex_stats&.position
    end

    AI_FIGURES.each do |figure|
      define_method(figure) { @ai[figure] }
    end

    def clicks
      google_clicks + bing_clicks + yandex_clicks
    end

    def http_status
      bing&.http_status
    end

    def google_crawled_at
      inspection&.last_crawled_at
    end

    def bing_crawled_at
      bing&.last_crawled_at
    end

    def bing_discovered_at
      bing&.discovered_at
    end

    def yandex_crawled_at
      yandex&.last_crawled_at
    end

    def last_modified_at
      sitemap_page.last_modified_at
    end

    def bing_state
      bing&.state || "unchecked"
    end

    def yandex_state
      yandex&.state || "unchecked"
    end

    # A blank verdict counts as excluded, as IndexCoverage counts it.
    def verdict
      inspection && (inspection.verdict.presence || "NEUTRAL")
    end

    def status
      @status ||= if error? then "error"
      elsif inspection.nil? then "unchecked"
      else {"PASS" => "indexed", "PARTIAL" => "warning"}.fetch(verdict, "excluded")
      end
    end

    def issues
      @issues ||= begin
        found = REASONS.select { |reason| send(:"#{reason}?") }
        found.unshift("indexed") if indexed?
        found << "other" if inspection && !indexed? && found.empty?
        # Only where Bing is known not to have it, so a page Bing hasn't
        # been asked about isn't counted as missing from it.
        found << "google_only" if indexed? && bing_state == "not_crawled"
        if inspection && !indexed? && bing_state == "crawled"
          found << "bing_only"
        end
        found << "yandex_excluded" if indexed? && yandex_state == "excluded"
        if inspection && !indexed? && yandex_state == "in_search"
          found << "yandex_only"
        end
        found
      end
    end

    def issue?(issue)
      issue == "all" || issues.include?(issue)
    end

    def sort_value(column)
      case column
      when "status" then STATUSES.keys.index(status)
      when "bing_state" then BING_STATES.keys.index(bing_state)
      when "yandex_state" then YANDEX_STATES.keys.index(yandex_state)
      else public_send(column)
      end
    end

    def to_csv_row
      [url, STATUSES.fetch(status), verdict, inspection&.coverage_state, google_crawled_at&.utc&.iso8601, BING_STATES.fetch(bing_state), http_status,
        bing_crawled_at&.utc&.iso8601, bing_discovered_at&.utc&.iso8601, last_modified_at&.utc&.iso8601, google_clicks, google_impressions,
        google_ctr&.round(4), google_position&.round(1), bing_clicks, bing_impressions, bing_ctr&.round(4), bing_position&.round(1),
        YANDEX_STATES.fetch(yandex_state), yandex&.reason, yandex_crawled_at&.utc&.iso8601, yandex_clicks, yandex_impressions,
        yandex_ctr&.round(4), yandex_position&.round(1), *@ai.values]
    end

    private

    def fetch_state
      inspection&.page_fetch_state
    end

    def coverage
      inspection&.coverage_state.to_s
    end

    def indexed?
      inspection&.indexed? || false
    end

    def error?
      ERROR_FETCHES.include?(fetch_state) || verdict == "FAIL"
    end

    def not_found?
      (404..410).cover?(http_status.to_i) ||
        NOT_FOUND_FETCHES.include?(fetch_state)
    end

    def server_error?
      http_status.to_i == 403 ||
        http_status.to_i >= 500 ||
        SERVER_ERROR_FETCHES.include?(fetch_state)
    end

    def robots?
      inspection&.robots_txt_state == "DISALLOWED" ||
        fetch_state == "BLOCKED_ROBOTS_TXT"
    end

    def noindex?
      NOINDEX_STATES.include?(inspection&.indexing_state)
    end

    def redirecting?
      (300..399).cover?(http_status.to_i) ||
        fetch_state == "REDIRECT_ERROR" ||
        coverage.match?(/redirect/i)
    end

    def canonical?
      inspection&.canonical_mismatch? || coverage.match?(/canonical/i)
    end

    def not_crawled?
      google_crawled_at.nil? && bing_crawled_at.nil?
    end
  end

  class Folder
    include SearchFigures

    attr_reader :path, :name, :pages, :children

    def initialize(path, name)
      @path = path
      @name = name
      @pages = []
      @children = {}
    end

    def root?
      path.empty?
    end

    def child(name)
      @children[name] ||= Folder.new(
        [path.presence, name].compact.join("/"),
        name
      )
    end

    def all_pages
      @all_pages ||= pages + children.values.flat_map(&:all_pages)
    end

    # Busiest first, as Bing's explorer lists them, so where the traffic is
    # reads at the top.
    def sorted_children
      children.values.sort_by { |folder| [-folder.clicks, folder.name] }
    end

    def clicks
      all_pages.sum(&:clicks)
    end

    %i[google_clicks google_impressions bing_clicks bing_impressions yandex_clicks yandex_impressions].each do |figure|
      define_method(figure) { all_pages.sum(&figure) }
    end

    # None while no page has one, so an upload without clicks isn't read as
    # a folder no one clicked.
    AI_FIGURES.each do |figure|
      define_method(figure) do
        known = all_pages.filter_map(&figure)
        known.sum if known.any?
      end
    end

    # So a page shown once can't drag the folder about, and one never shown,
    # having no position, can't count as nought.
    %w[google bing yandex].each do |engine|
      define_method(:"#{engine}_position") do
        ranked = all_pages.select(&:"#{engine}_position")
        weight = ranked.sum(&:"#{engine}_impressions")
        ranked.sum do |page|
          page.public_send(:"#{engine}_position") * page.public_send(:"#{engine}_impressions")
        end.fdiv(weight) if weight.positive?
      end
    end

    def indexed
      all_pages.count { |page| page.status == "indexed" }
    end

    def bing_crawled
      all_pages.count { |page| page.bing_state == "crawled" }
    end

    def yandex_in_search
      all_pages.count { |page| page.yandex_state == "in_search" }
    end

    def statuses
      counts = all_pages.map(&:status).tally
      STATUSES.keys.index_with { |status| counts.fetch(status, 0) }
    end

    # Each folder from the top down to this one, so the way back up can be
    # shown and opened.
    def trail(root)
      path.split("/").each_with_object([root]) do |name, folders|
        folders << folders.last.children.fetch(name)
      end
    end

    def contains?(other)
      root? || other.path == path || other.path.start_with?("#{path}/")
    end
  end

  attr_reader :period, :issue, :root, :folder

  def initialize(period, issue: nil, folder: nil)
    @period = period
    @issue = issue.presence_in(ISSUES.keys) || "all"
    @root = Folder.new("", nil)
    pages.each do |page|
      page.segments[0...-1].reduce(@root) { |parent, name| parent.child(name) }.pages << page
    end
    @folder = find_folder(folder.to_s) || @root
  end

  def ai_pages
    @ai_pages ||= AiPageFigures.new(
      google: Google::SearchConsole::GenerativeAiSummary.new(period),
      bing: Bing::AiSearch.new(period)
    )
  end

  def any?
    pages.any?
  end

  # In this folder alone, as a file explorer lists them; its folders are
  # listed apart.
  def listed_pages
    folder.pages.select { |page| page.issue?(issue) }
  end

  # Busiest first, as the folders are, so the pages that matter are on top
  # of a long folder like tags.
  def tree_pages(within)
    within.pages.select { |page| page.issue?(issue) }.sort_by do |page|
      [-page.clicks, page.name]
    end
  end

  def matching_pages(within = folder)
    within.all_pages.select { |page| page.issue?(issue) }
  end

  def matching_count(within)
    issue == "all" ? within.all_pages.size : matching_pages(within).size
  end

  def page(path)
    pages.find { |page| page.path == path } if path.present?
  end

  def to_csv(rows)
    CSV.generate do |csv|
      csv << [*CSV_COLUMNS, *ai_pages.csv_headings]
      rows.each { |page| csv << page.to_csv_row }
    end
  end

  private

  def find_folder(path)
    path.split("/").compact_blank.reduce(@root) do |folder, name|
      folder&.children&.[](name)
    end
  end

  # The sitemap's pages, since those are the site as it stands; one taken
  # out of it has nothing to place it in a folder now.
  def pages
    @pages ||= begin
      listed = SitemapPage.in_sitemap.only(:url, :last_modified_at).to_a
      ids = listed.map(&:id)
      inspections = Google::SearchConsole::UrlInspection.where(:sitemap_page_id.in => ids).index_by(&:sitemap_page_id)
      infos = Bing::UrlInfo.where(:sitemap_page_id.in => ids).index_by(&:sitemap_page_id)
      statuses = Yandex::UrlStatus.where(:sitemap_page_id.in => ids).index_by(&:sitemap_page_id)
      google = Google::SearchConsole::Summary.new(period).pages
      bing = Bing::Insights.new(period).pages
      yandex = Yandex::Insights.new(period).pages
      listed.filter_map do |sitemap_page|
        path = IndexCoverage.path_of(sitemap_page.url)
        next unless path

        Page.new(
          sitemap_page: sitemap_page,
          path: path,
          inspection: inspections[sitemap_page.id],
          bing: infos[sitemap_page.id],
          yandex: statuses[sitemap_page.id],
          google_stats: google[path],
          bing_stats: bing[path],
          yandex_stats: yandex[path],
          ai: ai_pages.columns.to_h { |column| [column.key, column.total(path)] }
        )
      end.sort_by(&:path)
    end
  end
end
