# encoding: UTF-8

# A failed or skipped sync would otherwise leave nothing but a log line; a
# record shows when data last arrived and lets one be run again exactly as
# it was asked for.
class SyncRequest
  include Mongoid::Document
  include Mongoid::Timestamps

  Kind = Struct.new(
    :key,
    :section,
    :source,
    :page,
    :enqueue,
    keyword_init: true
  )

  # Lambdas, so a kind's job loads only when a sync is enqueued.
  KINDS = [
    Kind.new(
      key: "feed",
      section: "Feed entries",
      source: "Atom feed",
      page: :feed_entries_path,
      enqueue: ->(request) {
        SyncFeedJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "sitemap",
      section: "Sitemap pages",
      source: "Blog sitemap",
      page: :sitemap_pages_path,
      enqueue: ->(request) {
        SyncSitemapJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "search_console_performance",
      section: "Google search performance",
      source: "Search Console",
      page: :google_search_console_performance_path,
      enqueue: ->(request) {
        Google::SearchConsole::SyncJob.perform_later(request.days, request.to_date.iso8601, only: ["performance"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "search_console_sitemaps",
      section: "Google sitemaps",
      source: "Search Console",
      page: :google_search_console_sitemaps_path,
      enqueue: ->(request) {
        Google::SearchConsole::SyncJob.perform_later(only: ["sitemaps"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "sitemap_submission",
      section: "Google sitemap submission",
      source: "Search Console",
      page: :google_search_console_sitemaps_path,
      enqueue: ->(request) {
        Google::SearchConsole::SitemapSubmitJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "index_now",
      section: "IndexNow",
      source: "IndexNow",
      page: :bing_index_now_path,
      enqueue: ->(request) {
        IndexNowSubmitJob.perform_later(since: request.from_date&.iso8601, request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_performance",
      section: "Bing search performance",
      source: "Bing Webmaster Tools",
      page: :bing_performance_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["performance"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_url_inspections",
      section: "Bing URL inspection",
      source: "Bing Webmaster Tools",
      page: :bing_url_inspections_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["url_inspections"], limit: request.limit, request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_url_submission",
      section: "Bing URL submission",
      source: "Bing Webmaster Tools",
      page: :bing_url_submissions_path,
      enqueue: ->(request) {
        Bing::UrlSubmitJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_sitemaps",
      section: "Bing sitemaps",
      source: "Bing Webmaster Tools",
      page: :bing_sitemaps_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["sitemaps"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_crawl",
      section: "Bing crawl and indexing",
      source: "Bing Webmaster Tools",
      page: :bing_crawl_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["crawl"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_crawl_issues",
      section: "Bing crawl issues",
      source: "Bing Webmaster Tools",
      page: :bing_crawl_issues_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["crawl_issues"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_query_details",
      section: "Bing query pages",
      source: "Bing Webmaster Tools",
      page: :bing_performance_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["query_details"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_keywords",
      section: "Bing keyword volume",
      source: "Bing Webmaster Tools",
      page: :bing_performance_path,
      enqueue: ->(request) {
        Bing::SyncJob.perform_later(only: ["keywords"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "bing_sitemap_submission",
      section: "Bing sitemap submission",
      source: "Bing Webmaster Tools",
      page: :bing_sitemaps_path,
      enqueue: ->(request) {
        Bing::FeedSubmitJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_performance",
      section: "Yandex search performance",
      source: "Yandex Webmaster",
      page: :yandex_performance_path,
      enqueue: ->(request) {
        Yandex::SyncJob.perform_later(only: ["performance"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_url_statuses",
      section: "Yandex URL status",
      source: "Yandex Webmaster",
      page: :yandex_url_statuses_path,
      enqueue: ->(request) {
        Yandex::SyncJob.perform_later(only: ["url_statuses"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_site_health",
      section: "Yandex site health",
      source: "Yandex Webmaster",
      page: :yandex_site_health_path,
      enqueue: ->(request) {
        Yandex::SyncJob.perform_later(only: ["site_health"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_sitemaps",
      section: "Yandex sitemaps",
      source: "Yandex Webmaster",
      page: :yandex_sitemaps_path,
      enqueue: ->(request) {
        Yandex::SyncJob.perform_later(only: ["sitemaps"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_sitemap_submission",
      section: "Yandex sitemap submission",
      source: "Yandex Webmaster",
      page: :yandex_sitemaps_path,
      enqueue: ->(request) {
        Yandex::SitemapSubmitJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_recrawls",
      section: "Yandex re-crawl requests",
      source: "Yandex Webmaster",
      page: :yandex_recrawl_requests_path,
      enqueue: ->(request) {
        Yandex::SyncJob.perform_later(only: ["recrawls"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_history",
      section: "Yandex older data",
      source: "Yandex Webmaster",
      page: :yandex_history_exports_path,
      enqueue: ->(request) {
        Yandex::SyncJob.perform_later(only: ["history"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "yandex_recrawl_submission",
      section: "Yandex re-crawl submission",
      source: "Yandex Webmaster",
      page: :yandex_recrawl_requests_path,
      enqueue: ->(request) {
        Yandex::RecrawlSubmitJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "seznam_indexing",
      section: "Seznam crawl and indexing",
      source: "Seznam Webmaster",
      page: :seznam_indexing_path,
      enqueue: ->(request) {
        Seznam::SyncJob.perform_later(only: ["indexing"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "seznam_url_statuses",
      section: "Seznam URL status",
      source: "Seznam Webmaster",
      page: :seznam_url_statuses_path,
      enqueue: ->(request) {
        Seznam::SyncJob.perform_later(only: ["url_statuses"], request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "seznam_reindex_submission",
      section: "Seznam reindex submission",
      source: "Seznam Webmaster",
      page: :seznam_reindex_requests_path,
      enqueue: ->(request) {
        Seznam::ReindexSubmitJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "url_inspections",
      section: "Google URL inspection",
      source: "Search Console",
      page: :google_search_console_url_inspections_path,
      enqueue: ->(request) {
        Google::SearchConsole::SyncJob.perform_later(
          only: ["url_inspections"],
          limit: request.limit,
          request_id: request.id.to_s
        )
      }
    ),
    Kind.new(
      key: "mixpanel",
      section: "Mixpanel events & sessions",
      source: "Mixpanel",
      page: :mixpanel_overview_path,
      enqueue: ->(request) {
        Mixpanel::SyncJob.perform_later(request.days, request.to_date.iso8601, request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "mixpanel_annotations",
      section: "Mixpanel annotations",
      source: "Mixpanel",
      page: :mixpanel_overview_path,
      enqueue: ->(request) {
        Mixpanel::AnnotationJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "recaptcha_metrics",
      section: "reCAPTCHA scores",
      source: "reCAPTCHA",
      page: :google_recaptcha_scores_path,
      enqueue: ->(request) {
        Google::Recaptcha::MetricsSyncJob.perform_later(request_id: request.id.to_s)
      }
    ),
    Kind.new(
      key: "page_speed",
      section: "PageSpeed",
      source: "PageSpeed Insights",
      page: :google_page_speed_results_path,
      enqueue: ->(request) {
        Google::PageSpeed::SyncJob.perform_later(
          limit: (request.limit || Google::PageSpeed::SyncService::DEFAULT_LIMIT),
          request_id: request.id.to_s
        )
      }
    ),
    Kind.new(
      key: "safe_browsing",
      section: "Link safety",
      source: "Safe Browsing",
      page: :google_safe_browsing_link_checks_path,
      enqueue: ->(request) {
        Google::SafeBrowsing::SyncJob.perform_later(request_id: request.id.to_s)
      }
    )
  ].index_by(&:key).freeze

  TRIGGERS = {
    "admin" => "Admin",
    "resync" => "Resync",
    "rake" => "Rake task",
    "job" => "Background job"
  }.freeze
  STATUSES = %w[queued running succeeded partial failed].freeze
  IN_PROGRESS = %w[queued running].freeze
  # A sync with some errors still brought data in, so it counts as a sync.
  COMPLETED = %w[succeeded partial].freeze
  PUSH_TITLES = {
    "succeeded" => "succeeded",
    "partial" => "finished with errors",
    "failed" => "failed"
  }.freeze
  # A run can fail item by item; the first few errors say what went wrong
  # without bloating the document.
  MAX_STORED_ERRORS = 20
  # Longer than most syncs take, so only a lost or crashed run reads as stalled.
  STALE_AFTER = 1.hour
  # A run over the whole blog outlasts STALE_AFTER, and would read as stalled
  # while still going.
  STALE_AFTER_PER_PAGE = {
    "bing_url_inspections" => 12.seconds,
    "page_speed" => Google::PageSpeed::SyncService::TIME_PER_PAGE,
    "url_inspections" => Google::SearchConsole::UrlInspectionSyncService::TIME_PER_PAGE
  }.freeze

  field :kind, type: String
  field :trigger, type: String, default: "job"
  field :status, type: String, default: "queued"
  field :from_date, type: Date
  field :to_date, type: Date
  field :limit, type: Integer
  field :created_count, type: Integer
  field :updated_count, type: Integer
  field :unchanged_count, type: Integer
  field :error_count, type: Integer, default: 0
  field :error_messages, type: Array, default: []
  field :started_at, type: Time
  field :finished_at, type: Time

  # Sorts carry an _id tiebreaker, which an index without it can't serve.
  index({created_at: -1, _id: 1})
  index({kind: 1, status: 1, finished_at: -1})
  index({kind: 1, created_at: -1, _id: -1})

  validates :kind, inclusion: {in: ->(_) { KINDS.keys }}
  validates :trigger, inclusion: {in: TRIGGERS.keys}
  validates :status, inclusion: {in: STATUSES}

  class << self
    def enqueue(kind, trigger: "admin", **attributes)
      create!(kind: kind, trigger: trigger, **attributes).tap(&:enqueue)
    end

    # So a sync run without a request (a rake task, or a job enqueued
    # elsewhere) is still recorded.
    def track(kind, request_id: nil, trigger: "job", **attributes, &sync)
      request = (where(id: request_id).first if request_id) || create!(
        kind: kind,
        trigger: trigger,
        **attributes
      )
      request.run(&sync)
    end

    def range(days, ending = Date.current)
      days = days.to_i.clamp(1..)
      {from_date: ending - (days - 1), to_date: ending}
    end

    def last_completed(kind)
      where(kind: kind, :status.in => COMPLETED).order(finished_at: :desc).first
    end

    # In one query, as a page listing every kind would otherwise ask once for each.
    def last_finished_by_kind
      collection.aggregate([
        {"$match" => where(:status.in => COMPLETED).selector},
        {
          "$group" => {
            "_id" => "$kind",
            "finished_at" => {"$max" => "$finished_at"}
          }
        }
      ]).to_h { |row| [row["_id"], row["finished_at"]&.in_time_zone] }
    end

    def latest(kind)
      where(kind: kind).order(created_at: :desc, _id: :desc).first
    end

    # For syncs recorded before their errors were redacted.
    def redact_stored
      where(error_messages: %r{https?://}).only(:error_messages).each.count do |request|
        redacted = request.error_messages.map do |message|
          ExternalCall.redact_urls(message)
        end
        request.set(error_messages: redacted) if redacted != request.error_messages
      end
    end

    def freshness
      KINDS.keys.to_h { |kind| [kind, [last_completed(kind), latest(kind)]] }
    end
  end

  def run
    update!(status: "running", started_at: Time.current)
    result = yield
    update!(
      status: status_for(result),
      finished_at: Time.current,
      created_count: result.created,
      updated_count: result.updated,
      unchanged_count: result.unchanged,
      error_count: result.errors.size,
      error_messages: result.errors.first(MAX_STORED_ERRORS).map do |error|
        ExternalCall.redact_urls(error.to_s)
      end
    )
    notify_result
    result
  rescue StandardError => e
    # Left running, it would read as still in progress until it went stale.
    update!(
      status: "failed",
      finished_at: Time.current,
      error_count: 1,
      error_messages: [ExternalCall.redact_urls("#{e.class}: #{e.message}")]
    )
    notify_result
    raise
  end

  def enqueue
    kind_info.enqueue.call(self)
  end

  def resync
    self.class.enqueue(kind, trigger: "resync", from_date: from_date, to_date: to_date, limit: limit)
  end

  # A kind since dropped has no entry left, but its past runs are still listed.
  def kind_info
    KINDS.fetch(kind) do
      Kind.new(
        key: kind,
        section: kind.to_s.humanize,
        source: "No longer synced",
        page: :sync_requests_path
      )
    end
  end

  def retired?
    !KINDS.key?(kind)
  end

  def section
    kind_info.section
  end

  def source
    kind_info.source
  end

  def trigger_label
    TRIGGERS.fetch(trigger, trigger)
  end

  def days
    (to_date - from_date).to_i + 1 if from_date && to_date
  end

  def duration
    finished_at - started_at if started_at && finished_at
  end

  def rows
    if finished_at && created_count
      [created_count, updated_count, unchanged_count].compact.sum
    end
  end

  # A queued job is lost when the process restarts (the queue is in
  # memory), and a crash can stop one midway, so an old unfinished request
  # is shown as stalled rather than in progress forever.
  def stalled?
    IN_PROGRESS.include?(status) && updated_at && updated_at < stale_after.ago
  end

  def stale_after
    [STALE_AFTER, limit.to_i * STALE_AFTER_PER_PAGE.fetch(kind, 0.seconds)].max
  end

  def in_progress?
    IN_PROGRESS.include?(status) && !stalled?
  end

  def display_status
    stalled? ? "stalled" : status
  end

  def to_s
    "#{section} sync"
  end

  private

  # Every outcome, since which ones are worth a push is each device's choice.
  # Tagged by kind, so a sync's latest result replaces its last alert rather
  # than piling them up, and a pass clears the failure before it.
  def notify_result
    body = if error_messages.present?
      "#{source}: #{error_messages.first}"
    else
      "#{source}: #{created_count} new, #{updated_count} updated"
    end
    PushSubscription.notify(
      title: "#{self} #{PUSH_TITLES.fetch(status)}",
      body: body,
      path: Rails.application.routes.url_helpers.sync_requests_path(status: status),
      tag: "sync-#{kind}",
      topic: "sync_#{status}"
    )
  end

  # Same rule as the rake tasks' exit code, so a run can't pass in one and
  # fail in the other.
  def status_for(result)
    return "succeeded" if result.errors.empty?

    result.failed? ? "failed" : "partial"
  end
end
