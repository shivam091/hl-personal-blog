# encoding: UTF-8

Rails.application.routes.draw do
  # Rails' own controller, outside Authentication, so the host's health
  # check reaches it signed out.
  get "up" => "rails/health#show", as: :rails_health_check

  # Outside Authentication so the browser can fetch it signed out.
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker, defaults: {format: "js"}

  resource :session, only: %i[new create destroy]
  resource :session_code, path: "session/verify", path_names: {new: ""}, only: %i[new create]
  resource :session_recovery_code, path: "session/recovery", path_names: {new: ""}, only: %i[new create]

  # Posted to by other services rather than visited, so outside the session.
  namespace :webhooks do
    post "brevo", to: "brevo#create"
  end

  # Their ids are page slugs like "/post/x" (and "/" for the home page), so
  # the slashes are escaped into one segment and dots don't start a format.
  resources :page_views, only: %i[index show], path: "page-views", constraints: {id: /.+/}
  resources :page_likes, only: %i[index show], path: "page-likes", constraints: {id: /.+/}
  resources :newsletter_subscribers, only: %i[index show destroy], path: "newsletter-subscribers"
  resources :messages, only: %i[index show] do
    patch :review, on: :member
  end

  # Reports join figures from several sources, or sum up the app's own
  # running, so they sit apart from the pages of any one source.
  namespace :reports do
    resource :month_and_year_review, only: :show, path: "month-and-year-review"
    resources :countries, only: :index
    resources :google_insights, only: :index, path: "google-insights"
    resources :bing_insights, only: :index, path: "bing-insights"
    resources :yandex_insights, only: :index, path: "yandex-insights"
    resource :site_explorer, only: :show, path: "site-explorer"
    resources :ranking_opportunities, only: :index, path: "ranking-opportunities"
    resources :mixpanel_insights, only: :index, path: "mixpanel-insights"
    resource :content, only: :show, controller: "content"
    resource :content_decay, only: :show, path: "content-decay", controller: "content_decay"
    resources :topic_gaps, only: :index, path: "topic-gaps"
    resource :content_scorecard, only: :show, path: "content-scorecard"
    resources :messages, only: :index
    resource :newsletter, only: :show
    resource :data_quality, only: :show, path: "data-quality", controller: "data_quality"
    resource :consent, only: :show, controller: "consent"
    resource :festive_banner, only: :show, path: "festive-banner", controller: "festive_banner"
    resources :requests, only: :index
    resource :sync_health, only: :show, path: "sync-health", controller: "sync_health"
    resource :api_health, only: :show, path: "api-health", controller: "api_health"
  end

  # Mails already sent, past exports and the installed app's shortcuts still hold the old addresses.
  {
    "/reports/search-insights" => "/reports/google-insights",
    "/reports/mixpanel" => "/reports/mixpanel-insights",
    "/monitoring/requests" => "/reports/requests",
    "/monitoring/sync-health" => "/reports/sync-health",
    "/monitoring/api-health" => "/reports/api-health"
  }.each do |old_path, new_path|
    get old_path, to: redirect { |_params, request|
      request.fullpath.sub(old_path, new_path)
    }
  end

  # Ids are entry URLs, so dots mustn't start a format.
  resources :feed_entries, only: %i[index show], path: "feed-entries", constraints: {id: /.+/} do
    post :sync, on: :collection
    post :notify, on: :member
    post :resend, on: :member
  end

  # Under the pages' path, so the menu's one link stays current on both tabs.
  get "sitemap-pages/images", to: "sitemap_images#index", as: :sitemap_images
  resources :sitemap_pages, only: :index, path: "sitemap-pages" do
    post :sync, on: :collection

    member do
      patch :request_indexing, path: "request-indexing"
      post :inspect_url, path: "inspect"
    end
  end

  # One section, as Mixpanel's own app has, with the sessions behind every
  # figure a click away.
  namespace :mixpanel do
    get "/", to: "reports#overview", as: :overview
    post "sync", to: "reports#sync", as: :sync
    post "annotations", to: "reports#annotate", as: :annotations
    get "sessions", to: "sessions#index", as: :sessions
    get "sessions/:id", to: "sessions#show", as: :session, constraints: {id: %r{[^/]+}}, format: false
    get "visitors", to: "visitors#index", as: :visitors
    get "visitors/:id", to: "visitors#show", as: :visitor, constraints: {id: %r{[^/]+}}, format: false
    # The breakdown is a required segment, so sort and page links carry it.
    get "explore", to: "explore#index", defaults: {breakdown: "device"}, as: :explore
    get "explore/:breakdown", to: "explore#index", as: :explore_breakdown
    get "pages", to: "reports#pages", as: :pages
    get "acquisition", to: "reports#acquisition", as: :acquisition
    get "conversions", to: "reports#conversions", as: :conversions
    get "retention", to: "reports#retention", as: :retention
    get "interactions", to: "reports#interactions", as: :interactions
    get "search", to: "reports#search", as: :search
    get "web-vitals", to: "reports#web_vitals", as: :web_vitals
    get "issues", to: "reports#issues", as: :issues
    post "issues/:kind/clear", to: "reports#clear_issues", as: :clear_issues, constraints: {kind: /rage_click|dead_click|js_error/}
    get "events", to: "events#index", as: :events
    # Any character but a slash, since Mixpanel's own names hold "$", "[" and spaces.
    get "events/:name", to: "events#show", as: :event, constraints: {name: %r{[^/]+}}, format: false
    get "quota", to: "quotas#show", as: :quota
    get "usage", to: "usages#show", as: :usage
  end

  # A report's breakdown is a required segment because url_for only carries
  # required ones into sort and page links.
  namespace :google do
    namespace :search_console, path: "search-console" do
      get "performance", to: "performance#index", defaults: {breakdown: "pages"}, as: :performance
      get "performance/:breakdown", to: "performance#index", as: :performance_breakdown
      post "performance/:breakdown/sync", to: "performance#sync", as: :performance_sync
      post "performance/hours/clear", to: "performance#clear_hours", defaults: {breakdown: "hours"}, as: :performance_clear_hours
      resources :sitemaps, only: :index do
        post :sync, on: :collection
        post :submit, on: :collection
      end
      resources :url_inspections, only: %i[index show], path: "url-inspections" do
        post :sync, on: :collection
      end
      resources :images, only: :index
      get "generative-ai", to: "generative_ai#index", defaults: {breakdown: "pages"}, as: :generative_ai
      get "generative-ai/:breakdown", to: "generative_ai#index", as: :generative_ai_breakdown,
        constraints: {breakdown: /pages|countries|devices|dates/}
      post "generative-ai", to: "generative_ai#create"
    end

    namespace :page_speed, path: "pagespeed" do
      # By query, since the page is named by a full URL and its device.
      resource :history, only: :show
      resources :results, only: :index, path: "" do
        post :sync, on: :collection
      end
    end

    namespace :safe_browsing, path: "link-safety" do
      resources :link_checks, only: :index, path: "" do
        post :sync, on: :collection
      end
    end

    namespace :recaptcha do
      resources :scores, only: :index do
        post :sync, on: :collection
      end
    end
  end

  # Bing Webmaster Tools' reports, and IndexNow, which Google doesn't read,
  # so it sits with them. A breakdown is a required segment, as Google's are.
  namespace :bing do
    get "performance", to: "performance#index", defaults: {breakdown: "pages"}, as: :performance
    # The other breakdowns' route would take these two if it came first.
    scope "performance/:breakdown", controller: "breakdown_uploads", constraints: {breakdown: /countries|devices/} do
      get "/", action: :index, as: :performance_upload
      post "/", action: :create
    end
    get "performance/:breakdown", to: "performance#index", as: :performance_breakdown
    post "performance/:breakdown/sync", to: "performance#sync", as: :performance_sync
    get "ai-performance", to: "ai_performance#index", as: :ai_performance
    post "ai-performance", to: "ai_performance#create"
    resource :index_now, only: :show, path: "index-now", controller: "index_now" do
      post :submit
      post :submit_selected, path: "submit-selected"
    end
    resources :sitemaps, only: :index do
      post :sync, on: :collection
      post :submit, on: :collection
    end
    resources :url_inspections, only: :index, path: "url-inspections" do
      post :sync, on: :collection
      post :inspect_selected, on: :collection, path: "inspect-selected"
    end
    resources :url_submissions, only: %i[index create], path: "url-submission"
    resource :crawl, only: :show, controller: "crawl" do
      post :sync
    end
    # Outside the crawl page's path, the menu and breadcrumbs would lose their place.
    resources :crawl_failures, only: :show, path: "crawl/failures", param: :date
    resource :crawl_issues, only: :show, path: "crawl-issues", controller: "crawl_issues" do
      post :sync
    end
  end

  namespace :yandex do
    get "performance", to: "performance#index", defaults: {breakdown: "pages"}, as: :performance
    get "performance/:breakdown", to: "performance#index", as: :performance_breakdown
    post "performance/:breakdown/sync", to: "performance#sync", as: :performance_sync
    resources :url_statuses, only: :index, path: "url-status" do
      post :sync, on: :collection
    end
    resource :site_health, only: :show, path: "site-health", controller: "site_health" do
      post :sync
    end
    resources :history_exports, only: %i[index create], path: "older-data" do
      post :sync, on: :collection
    end
    resources :recrawl_requests, only: %i[index create], path: "recrawl-requests" do
      post :sync, on: :collection
    end
    resources :sitemaps, only: :index do
      post :sync, on: :collection
      post :submit, on: :collection
    end
  end

  namespace :seznam do
    resource :indexing, only: :show, controller: "indexing" do
      post :sync
    end
    resources :url_statuses, only: :index, path: "url-status" do
      post :sync, on: :collection
    end
    resources :reindex_requests, only: %i[index create], path: "reindex-requests"
  end

  resources :request_logs, only: %i[index show destroy], path: "request-logs" do
    collection do
      post :clear
      delete :destroy_selected, path: "selected"
    end
  end

  resources :sync_requests, only: %i[index destroy], path: "sync-requests" do
    post :resync, on: :member
    delete :destroy_selected, on: :collection, path: "selected"
  end

  resources :external_calls, only: %i[index destroy], path: "external-calls" do
    delete :destroy_selected, on: :collection, path: "selected"
  end

  # Re-exporting is following the stored export URL, so there's no action
  # for it here.
  resources :export_requests, only: %i[index destroy], path: "export-requests" do
    delete :destroy_selected, on: :collection, path: "selected"
  end

  # Keyed by screen rather than an id, since each has at most one setting
  # and resetting one deletes it.
  resources :screen_layouts, only: %i[index edit update destroy], path: "settings/layouts", param: :screen
  resources :saved_searches, only: %i[index create destroy], path: "settings/saved-searches"
  resources :push_subscriptions, only: %i[index create update destroy], path: "settings/notifications" do
    collection do
      delete :unsubscribe, path: "this-device"
      post :send_test, path: "test"
    end
  end

  root "dashboard#show"
end
