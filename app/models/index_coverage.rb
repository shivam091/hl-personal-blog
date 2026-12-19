# encoding: UTF-8

class IndexCoverage
  # Edged at the usual "refresh it" checkpoints, so a bucket says which
  # pages are due.
  AGE_BUCKETS = {
    "Under 30 days" => 0...30,
    "30–90 days" => 30...90,
    "90–180 days" => 90...180,
    "180–365 days" => 180...365,
    "Over a year" => 365..
  }.freeze

  # Spans in which Google usually gets round to a page, so a bucket past
  # them says the wait is no longer normal.
  WAIT_BUCKETS = {
    "Under a week" => 0...7,
    "1–4 weeks" => 7...28,
    "1–3 months" => 28...90,
    "Over 3 months" => 90..
  }.freeze

  Waiting = Struct.new(:page, :days, :requested, keyword_init: true)

  # Google recrawls a page it thinks is changing within weeks; past these
  # its copy is likely older than the page.
  CRAWL_BUCKETS = WAIT_BUCKETS
  NEVER_CRAWLED = "Never crawled"

  Stale = Struct.new(:page, :crawled_at, :changed_at, keyword_init: true)

  def initialize(today: Date.current)
    @today = today
  end

  def total
    @total ||= SitemapPage.in_sitemap.count
  end

  def indexed
    @indexed ||= Google::SearchConsole::UrlInspection.indexed_pages.count
  end

  def any?
    total.positive?
  end

  def verdicts
    listed_inspections.pluck(:verdict).map do |verdict|
      verdict.presence || "NEUTRAL"
    end.tally
  end

  # Most recently changed first, since a new or updated post missing from the
  # index is the one costing traffic now.
  def not_indexed(limit: 10)
    Google::SearchConsole::UrlInspection.not_indexed_pages.order(last_modified_at: :desc).limit(limit)
  end

  def ages
    dates = SitemapPage.in_sitemap.pluck(:last_modified_at).filter_map do |time|
      (@today - time.to_date).to_i if time
    end
    AGE_BUCKETS.transform_values do |range|
      dates.count { |days| range.cover?(days) }
    end
  end

  # From the request to index a page when one was made, otherwise from the
  # page's last change, since that's when Google could first have seen it.
  # Longest first, as those are the ones Google may have passed over.
  def waiting
    @waiting ||= begin
      requested = Google::SearchConsole::IndexRequest.pluck(:sitemap_page_id, :requested_at).to_h
      Google::SearchConsole::UrlInspection.not_indexed_pages.only(:url, :last_modified_at).filter_map do |page|
        since = requested[page.id] || page.last_modified_at
        Waiting.new(
          page: page,
          days: (@today - since.to_date).to_i,
          requested: requested.key?(page.id)
        ) if since
      end
    end.sort_by { |row| [-row.days, row.page.url] }
  end

  def waiting_ages
    WAIT_BUCKETS.transform_values do |range|
      waiting.count { |row| range.cover?(row.days) }
    end
  end

  # Newest first, as a new entry the sitemap hasn't picked up is the one
  # Google can't find yet.
  def entries_missing_from_sitemap
    paths = sitemap_paths.map { |path| path.chomp("/") }.to_set
    FeedEntry.order(published_at: :desc).only(:_id, :name, :published_at).reject do |entry|
      paths.include?(path_of(entry.url).to_s.chomp("/"))
    end
  end

  # Only under an entry type's path, since tag, category and listing pages
  # are in the sitemap but never in the feed. One here is usually an entry
  # renamed or taken down whose old address the sitemap still offers.
  def sitemap_entries_missing_from_feed
    paths = FeedEntry.pluck(:_id).filter_map { |url| path_of(url)&.chomp("/") }.to_set
    sections = FeedEntry::TYPES.map { |type| "/#{type}/" }
    SitemapPage.in_sitemap.order(url: :asc).only(:url).select do |page|
      path = path_of(page.url)
      path&.start_with?(*sections) && !paths.include?(path.chomp("/"))
    end
  end

  # Inspected pages only, as only an inspection says when Google last came;
  # one it never came to gets its own bucket rather than counting as old.
  def crawl_ages
    ages = inspections.map do |inspection|
      inspection.last_crawled_at &&
        (@today - inspection.last_crawled_at.to_date).to_i
    end
    CRAWL_BUCKETS.transform_values do |range|
      ages.count { |days| days && range.cover?(days) }
    end.merge(NEVER_CRAWLED => ages.count(&:nil?))
  end

  def inspected?
    inspections.any?
  end

  # Changed since Google last crawled them, so search still shows the old
  # page; most read first, since that's where the old copy costs most.
  def changed_since_crawl(views = {})
    inspections.filter_map do |inspection|
      page = inspection.sitemap_page
      unless page&.last_modified_at &&
        inspection.last_crawled_at &&
        page.last_modified_at > inspection.last_crawled_at
        next
      end

      Stale.new(
        page: page,
        crawled_at: inspection.last_crawled_at,
        changed_at: page.last_modified_at
      )
    end.sort_by do |row|
      [-views.fetch(path_of(row.page.url), 0), row.crawled_at, row.page.url]
    end
  end

  # Paths, so pages join with the blog's own and Google's figures.
  def indexed_paths
    @indexed_paths ||= Google::SearchConsole::UrlInspection.indexed_pages.pluck(:url).filter_map do |url|
      path_of(url)
    end.to_set
  end

  def sitemap_paths
    @sitemap_paths ||= SitemapPage.in_sitemap.pluck(:url).filter_map do |url|
      path_of(url)
    end.to_set
  end

  class << self
    def path_of(url)
      URI.parse(url.to_s).path.presence || "/"
    rescue URI::InvalidURIError
      nil
    end
  end

  private

  def inspections
    @inspections ||= listed_inspections.includes(:sitemap_page).only(:last_crawled_at, :sitemap_page_id).to_a
  end

  # A page gone from the sitemap is no longer inspected, so its last answer
  # would count for good.
  def listed_inspections
    Google::SearchConsole::UrlInspection.where(:sitemap_page_id.in => SitemapPage.in_sitemap.pluck(:_id))
  end

  def path_of(url)
    self.class.path_of(url)
  end
end
