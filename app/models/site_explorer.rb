# encoding: UTF-8

require "csv"

# Search Console and Bing each judge a page on its own and neither groups
# pages by folder, so a whole section going wrong shows in neither. Joined
# in Ruby, as the pages, Google's and Bing's copies sit in separate
# databases that MongoDB can't join across.
class SiteExplorer
  # Google's alone, as only Google gives a verdict per page; Bing's say is
  # its own column, so neither engine's view is mixed into the other's.
  STATUSES = {
    "indexed" => "Indexed", "error" => "Error", "warning" => "Warning", "excluded" => "Excluded", "unchecked" => "Not inspected"
  }.freeze

  # Bing's own say, shown beside Google's, since a page Google has indexed
  # can still be one Bing has never fetched. Bing gives no index verdict
  # per page, so being crawled is as near as it gets.
  BING_STATES = {
    "crawled" => "Crawled", "not_crawled" => "Not crawled", "redirected" => "Redirected", "failed" => "Error",
    "refused" => "Couldn't check", "unchecked" => "Not checked"
  }.freeze

  NOT_FOUND_FETCHES = %w[NOT_FOUND SOFT_404].freeze
  SERVER_ERROR_FETCHES = %w[SERVER_ERROR ACCESS_DENIED ACCESS_FORBIDDEN].freeze
  ERROR_FETCHES = [*NOT_FOUND_FETCHES, *SERVER_ERROR_FETCHES, "BLOCKED_4XX", "INTERNAL_CRAWL_ERROR", "INVALID_URL"].freeze
  NOINDEX_STATES = %w[BLOCKED_BY_META_TAG BLOCKED_BY_HTTP_HEADER].freeze

  # Bing Site Explorer's filters, less "guidelines issues", which neither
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
    "bing_only" => "Crawled by Bing, not indexed by Google"
  }.freeze
  # Listed by name, so "other" can tell a page with a known reason apart.
  REASONS = %w[not_found server_error robots noindex redirecting canonical not_crawled].freeze

  CSV_COLUMNS = ["URL", "Google status", "Google verdict", "Google coverage", "Google last crawled", "Bing", "Bing HTTP status", "Bing last crawled",
    "Bing discovered", "Last changed", "Google clicks", "Google impressions", "Google CTR", "Google position", "Bing clicks", "Bing impressions",
    "Bing CTR", "Bing position"].freeze

  # As each engine works them out, so the figures match its own reports and
  # a folder's read as its pages' do.
  module SearchFigures
    %w[google bing].each do |engine|
      define_method(:"#{engine}_ctr") do
        impressions = public_send(:"#{engine}_impressions")
        public_send(:"#{engine}_clicks").fdiv(impressions) if impressions.positive?
      end
    end
  end

  class Page
    include SearchFigures

    attr_reader :crawled_page, :path, :inspection, :bing

    def initialize(crawled_page:, path:, inspection:, bing:, google_stats:, bing_stats:)
      @crawled_page = crawled_page
      @path = path
      @inspection = inspection
      @bing = bing
      @google_stats = google_stats
      @bing_stats = bing_stats
    end

    def url
      crawled_page.url
    end

    def id
      crawled_page.id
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

    def google_position
      @google_stats&.position
    end

    def bing_position
      @bing_stats&.position
    end

    def clicks
      google_clicks + bing_clicks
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

    def last_modified_at
      crawled_page.last_modified_at
    end

    def bing_state
      bing&.state || "unchecked"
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
        found << "bing_only" if inspection && !indexed? && bing_state == "crawled"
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
      else public_send(column)
      end
    end

    def to_csv_row
      [url, STATUSES.fetch(status), verdict, inspection&.coverage_state, google_crawled_at&.utc&.iso8601, BING_STATES.fetch(bing_state), http_status,
        bing_crawled_at&.utc&.iso8601, bing_discovered_at&.utc&.iso8601, last_modified_at&.utc&.iso8601, google_clicks, google_impressions,
        google_ctr&.round(4), google_position&.round(1), bing_clicks, bing_impressions, bing_ctr&.round(4), bing_position&.round(1)]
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
      (404..410).cover?(http_status.to_i) || NOT_FOUND_FETCHES.include?(fetch_state)
    end

    def server_error?
      http_status.to_i == 403 || http_status.to_i >= 500 || SERVER_ERROR_FETCHES.include?(fetch_state)
    end

    def robots?
      inspection&.robots_txt_state == "DISALLOWED" || fetch_state == "BLOCKED_ROBOTS_TXT"
    end

    def noindex?
      NOINDEX_STATES.include?(inspection&.indexing_state)
    end

    def redirecting?
      (300..399).cover?(http_status.to_i) || fetch_state == "REDIRECT_ERROR" || coverage.match?(/redirect/i)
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
      @children[name] ||= Folder.new([path.presence, name].compact.join("/"), name)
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

    %i[google_clicks google_impressions bing_clicks bing_impressions].each do |figure|
      define_method(figure) { all_pages.sum(&figure) }
    end

    # So a page shown once can't drag the folder about, and one never shown,
    # having no position, can't count as nought.
    %w[google bing].each do |engine|
      define_method(:"#{engine}_position") do
        ranked = all_pages.select(&:"#{engine}_position")
        weight = ranked.sum(&:"#{engine}_impressions")
        ranked.sum { |page| page.public_send(:"#{engine}_position") * page.public_send(:"#{engine}_impressions") }.fdiv(weight) if weight.positive?
      end
    end

    def indexed
      all_pages.count { |page| page.status == "indexed" }
    end

    def bing_crawled
      all_pages.count { |page| page.bing_state == "crawled" }
    end

    def statuses
      counts = all_pages.map(&:status).tally
      STATUSES.keys.index_with { |status| counts.fetch(status, 0) }
    end

    # Each folder from the top down to this one, so the way back up can be
    # shown and opened.
    def trail(root)
      path.split("/").each_with_object([root]) { |name, folders| folders << folders.last.children.fetch(name) }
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
    pages.each { |page| page.segments[0...-1].reduce(@root) { |parent, name| parent.child(name) }.pages << page }
    @folder = find_folder(folder.to_s) || @root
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
    within.pages.select { |page| page.issue?(issue) }.sort_by { |page| [-page.clicks, page.name] }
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
      csv << CSV_COLUMNS
      rows.each { |page| csv << page.to_csv_row }
    end
  end

  private

  def find_folder(path)
    path.split("/").compact_blank.reduce(@root) { |folder, name| folder&.children&.[](name) }
  end

  # The sitemap's pages, since those are the site as it stands; one taken
  # out of it has nothing to place it in a folder now.
  def pages
    @pages ||= begin
      crawled = CrawledPage.in_sitemap.only(:url, :last_modified_at).to_a
      ids = crawled.map(&:id)
      inspections = Google::SearchConsole::UrlInspection.where(:crawled_page_id.in => ids).index_by(&:crawled_page_id)
      infos = Bing::UrlInfo.where(:crawled_page_id.in => ids).index_by(&:crawled_page_id)
      google = Google::SearchConsole::Summary.new(period).pages
      bing = Bing::Insights.new(period).pages
      crawled.filter_map do |crawled_page|
        path = IndexCoverage.path_of(crawled_page.url)
        next unless path

        Page.new(crawled_page: crawled_page, path: path, inspection: inspections[crawled_page.id], bing: infos[crawled_page.id],
          google_stats: google[path], bing_stats: bing[path])
      end.sort_by(&:path)
    end
  end
end
