# encoding: UTF-8

# Exists so new posts show up and last-modified dates stay current without
# entering them by hand. Images are kept too, so each can be followed in
# image search. Indexed status is left alone: only Google's crawl report
# knows it. Pages missing from the sitemap are kept, since a page dropping
# out is worth noticing rather than silently forgetting, and IndexNow is to
# be told it went.
class SitemapSyncService
  extend Callable

  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 20
  # So a misconfigured or looping sitemap index can't run on forever.
  MAX_SITEMAPS = 50

  def initialize(url: Blog.sitemap_url, connection: nil)
    @url = url
    @connection = connection
  end

  def call
    result = SyncResult.empty
    if @url.blank?
      return result.tap do
        result.errors << "No sitemap URL configured (credentials blog.url)"
      end
    end

    entries = sitemap_entries(@url)
    # Loaded up front so a large sitemap doesn't cost a query per URL.
    pages = SitemapPage.where(:url.in => entries.map(&:first)).index_by(&:url)

    entries.each do |url, lastmod, _images|
      sync_page(pages[url] || SitemapPage.new(url: url), lastmod, result)
    end
    mark_removed(entries.map(&:first), result)
    sync_images(entries, result)
    result
  rescue Faraday::Error, Nokogiri::XML::SyntaxError => e
    result.errors << "Couldn't read #{@url}: #{e.message}"
    result
  end

  private

  def sync_page(page, lastmod, result)
    page.last_modified_at = lastmod if lastmod
    page.removed_from_sitemap_at = nil
    save_record(page, result)
  end

  # A broken deploy serving no URLs would otherwise mark every page removed.
  def mark_removed(listed, result)
    return if listed.empty?

    result.updated += SitemapPage.in_sitemap.where(:url.nin => listed)
      .update_all(removed_from_sitemap_at: Time.current).modified_count
  end

  # Kept once, as a cover shared by several pages is one image to Google.
  def sync_images(entries, result)
    listed = {}
    entries.each do |page_url, lastmod, images|
      images.each { |url| listed[url] ||= [page_url, lastmod] }
    end
    known = SitemapImage.where(:url.in => listed.keys).index_by(&:url)

    listed.each do |url, (page_url, lastmod)|
      image = known[url] || SitemapImage.new(url: url)
      image.page_url = page_url
      image.last_modified_at = lastmod if lastmod
      save_record(image, result)
    end
  end

  def save_record(record, result)
    return result.unchanged += 1 unless record.new_record? || record.changed?

    outcome = record.new_record? ? :created : :updated
    if record.save
      result[outcome] += 1
    else
      result.errors << "#{record.url}: #{record.errors.full_messages.to_sentence}"
    end
  end

  # The blog may split its sitemap into several files as it grows.
  def sitemap_entries(url, fetched = [0])
    fetched[0] += 1
    raise Faraday::Error, "more than #{MAX_SITEMAPS} sitemaps" if fetched[0] > MAX_SITEMAPS

    document = Nokogiri::XML(connection.get(url).body) do |config|
      config.strict
    end
    # Sitemaps put everything in a namespace; it adds nothing for reading.
    document.remove_namespaces!

    if document.root&.name == "sitemapindex"
      document.xpath("//sitemap/loc").flat_map do |loc|
        sitemap_entries(loc.text.strip, fetched)
      end
    else
      document.xpath("//url").filter_map do |node|
        loc = node.at_xpath("loc")&.text&.strip
        images = node.xpath("image/loc").map { |image| image.text.strip }.compact_blank.uniq
        [loc, parse_lastmod(node.at_xpath("lastmod")&.text), images] if loc.present?
      end
    end
  end

  # MongoDB keeps only milliseconds, so a finer date would look changed on
  # every sync.
  def parse_lastmod(value)
    DateTime.iso8601(value.strip).to_time.floor(3) if value.present?
  rescue Date::Error
    nil
  end

  def connection
    @connection ||= Faraday.new(
      headers: {
        "Accept" => "application/xml",
        "User-Agent" => "harshal-ladhe-backend sitemap sync"
      },
      request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
    ) do |faraday|
      faraday.use ExternalCallRecorder, service: "Blog sitemap"
      faraday.response :raise_error
    end
  end
end
