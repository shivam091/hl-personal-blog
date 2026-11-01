# encoding: UTF-8

# Bing, Yandex, Seznam, Naver and Yep (which share submissions) don't read
# Search Console, and the sitemap ping is gone.
# Each page keeps IndexNow's answer, so a refused one is sent again rather
# than taken as done.
class IndexNowSubmitService
  ENDPOINT = "https://api.indexnow.org/indexnow"
  # The protocol's ceiling for one request.
  BATCH_SIZE = 10_000
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 20
  NOT_CONFIGURED = "No IndexNow key configured (credentials blog.index_now_key)"

  class << self
    def call(...)
      new(...).call
    end
  end

  def initialize(pages: CrawledPage.index_now_waiting, key: Blog.index_now_key, site: Blog.url, connection: nil)
    @pages = pages
    @key = key
    @site = site
    @connection = connection
  end

  def call
    result = SyncResult.empty
    return result.tap { result.errors << NOT_CONFIGURED } if @key.blank?
    return result.tap { result.errors << "No blog URL configured (credentials blog.url)" } if @site.blank?

    submitted = SyncLock.hold("index_now") do
      pages = @pages.only(:url).to_a.select { |page| on_the_blog?(page.url) }
      next if pages.empty?

      # IndexNow refuses the whole batch if it can't read the key back, so
      # this says why more plainly than its 403 would.
      next result.errors << "IndexNow: the key file at #{key_location} is missing or doesn't match" unless key_served?

      pages.each_slice(BATCH_SIZE) { |batch| submit(batch, result) }
    end
    result.errors << "IndexNow: another submission is already running, so this one was skipped" unless submitted
    result
  end

  private

  def submit(batch, result)
    response = connection.post(ENDPOINT, {host: host, key: @key, keyLocation: key_location, urlList: batch.map(&:url)}.to_json)
    record(batch, index_now_submitted_at: Time.current, index_now_status: response.status, index_now_error: nil)
    result.updated += batch.size
  rescue Faraday::Error => e
    status = e.respond_to?(:response_status) ? e.response_status : nil
    body = e.respond_to?(:response_body) ? e.response_body.to_s.strip : ""
    message = [status ? "HTTP #{status}" : e.message, body.presence&.truncate(200)].compact.join(": ")
    record(batch, index_now_status: status, index_now_error: message)
    result.errors << "IndexNow refused #{batch.size} #{"page".pluralize(batch.size)}: #{message}"
  end

  def record(batch, **fields)
    CrawledPage.where(:_id.in => batch.map(&:id)).update_all(index_now_attempted_at: Time.current, **fields)
  end

  def key_served?
    connection.get(key_location).body.to_s.strip == @key
  rescue Faraday::Error
    false
  end

  # IndexNow takes only pages on the host the key is served from.
  def on_the_blog?(url)
    URI.parse(url).host == host
  rescue URI::InvalidURIError
    false
  end

  def host
    URI.parse(@site).host
  end

  def key_location
    "#{@site.chomp("/")}/#{@key}.txt"
  end

  def connection
    @connection ||= Faraday.new(
      headers: {"Content-Type" => "application/json; charset=utf-8", "User-Agent" => "harshal-ladhe-backend IndexNow"},
      request: {open_timeout: OPEN_TIMEOUT, timeout: READ_TIMEOUT}
    ) do |faraday|
      faraday.use ExternalCallRecorder, service: "IndexNow"
      faraday.response :raise_error
    end
  end
end
