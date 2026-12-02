# encoding: UTF-8

Rails.application.routes.draw do
  # Rails' own controller, outside Authentication, so the host's health
  # check reaches it signed out.
  get "up" => "rails/health#show", as: :rails_health_check

  # Outside Authentication so the browser can fetch it signed out.
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker, defaults: {format: "js"}

  resource :session, only: %i[new create destroy]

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

  # Reports join the blog's own figures with Google's, so they sit apart from
  # the pages of either source.
  scope "reports" do
    resource :country_report, only: :show, path: "countries"
    resource :search_insight_report, only: :show, path: "search-insights"
    resource :ranking_opportunity_report, only: :show, path: "ranking-opportunities"
    resource :analytics_insight_report, only: :show, path: "analytics-insights"
    resource :content_report, only: :show, path: "content"
    resource :content_scorecard_report, only: :show, path: "content-scorecard"
    resource :message_report, only: :show, path: "messages"
    resource :newsletter_report, only: :show, path: "newsletter"
    resource :month_and_year_review_report, only: :show, path: "month-and-year-review"
    resource :data_quality_report, only: :show, path: "data-quality"
    resource :consent_report, only: :show, path: "consent"
    # Under the consent report so it is the one named in the breadcrumb and menus.
    resource :consent_page_gap_report, only: :show, path: "consent/pages"
    resource :content_decay_report, only: :show, path: "content-decay"
    resource :topic_gap_report, only: :show, path: "topic-gaps"
  end

  # Ids are entry URLs, so dots mustn't start a format.
  resources :feed_entries, only: %i[index show], path: "feed-entries", constraints: {id: /.+/} do
    post :sync, on: :collection
    post :notify, on: :member
    post :resend, on: :member
  end

  resources :crawled_pages, only: [], path: "crawled-pages" do
    post :sync, on: :collection

    member do
      patch :request_indexing, path: "request-indexing"
      post :inspect_url, path: "inspect"
    end
  end

  # A report's breakdown is a required segment because url_for only carries
  # required ones into sort and page links.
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
    get "pages", to: "reports#pages", as: :pages
    get "acquisition", to: "reports#acquisition", as: :acquisition
    get "conversions", to: "reports#conversions", as: :conversions
    get "retention", to: "reports#retention", as: :retention
    get "interactions", to: "reports#interactions", as: :interactions
    get "search", to: "reports#search", as: :search
    get "web-vitals", to: "reports#web_vitals", as: :web_vitals
    get "issues", to: "reports#issues", as: :issues
    get "events", to: "events#index", as: :events
    # Any character but a slash, since Mixpanel's own names hold "$", "[" and spaces.
    get "events/:name", to: "events#show", as: :event, constraints: {name: %r{[^/]+}}, format: false
    get "quota", to: "quotas#show", as: :quota
  end

  namespace :google do
    namespace :search_console, path: "search-console" do
      get "performance", to: "performance#index", defaults: {breakdown: "pages"}, as: :performance
      get "performance/:breakdown", to: "performance#index", as: :performance_breakdown
      post "performance/:breakdown/sync", to: "performance#sync", as: :performance_sync
      resources :sitemaps, only: :index do
        post :sync, on: :collection
        post :submit, on: :collection
      end
      resources :url_inspections, only: %i[index show], path: "url-inspections" do
        post :sync, on: :collection
      end
      get "generative-ai", to: "generative_ai#index", defaults: {breakdown: "pages"}, as: :generative_ai
      get "generative-ai/:breakdown", to: "generative_ai#index", as: :generative_ai_breakdown,
        constraints: {breakdown: /pages|countries|devices|dates/}
      post "generative-ai", to: "generative_ai#create"
    end

    # Paths named after GA's own report sections, so a page is found where it
    # would be in GA.
    namespace :analytics do
      get "acquisition", to: "acquisition#index", defaults: {breakdown: "user-acquisition"}, as: :acquisition
      get "acquisition/:breakdown", to: "acquisition#index", as: :acquisition_breakdown
      post "acquisition/:breakdown/sync", to: "acquisition#sync", as: :acquisition_sync
      get "engagement", to: "engagement#index", defaults: {breakdown: "events"}, as: :engagement
      # Under Engagement, as GA opens an event from its Events report. Any
      # character but a slash, since GA's names can hold dots.
      get "engagement/events/:event_name", to: "event_details#show", as: :event, constraints: {event_name: %r{[^/]+}}, format: false
      get "engagement/:breakdown", to: "engagement#index", as: :engagement_breakdown
      post "engagement/:breakdown/sync", to: "engagement#sync", as: :engagement_sync
      get "users", to: "users#index", defaults: {breakdown: "countries"}, as: :users
      get "users/:breakdown", to: "users#index", as: :users_breakdown
      post "users/:breakdown/sync", to: "users#sync", as: :users_sync
      get "retention", to: "retention#index", defaults: {breakdown: "new-vs-returning"}, as: :retention
      # Apart from Retention's breakdowns, since a cohort is asked of GA live.
      get "cohorts", to: "cohorts#show", as: :cohorts
      get "retention/:breakdown", to: "retention#index", as: :retention_breakdown
      post "retention/:breakdown/sync", to: "retention#sync", as: :retention_sync
      get "funnels", to: "funnels#show", as: :funnels
      resources :funnel_definitions, except: :show, path: "funnels/definitions"
      # Apart from the stored reports, since each is asked of GA live.
      get "page-flow", to: "page_flows#show", as: :page_flow
      get "stickiness", to: "stickiness#show", as: :stickiness
      get "cross-tab", to: "cross_tabs#show", as: :cross_tab
      get "site-search", to: "site_searches#show", as: :site_search
      get "web-vitals", to: "web_vitals#index", defaults: {breakdown: "lcp"}, as: :web_vitals
      get "web-vitals/:breakdown", to: "web_vitals#index", as: :web_vitals_breakdown
      post "web-vitals/:breakdown/sync", to: "web_vitals#sync", as: :web_vitals_sync
      get "settings", to: "settings#show", as: :settings
      # Custom metrics too, since GA names both by their parameter.
      post "settings/custom-dimensions", to: "settings#register_dimension", as: :settings_custom_dimensions
      post "settings/annotations", to: "settings#annotate", as: :settings_annotations
      get "quota", to: "quotas#show", as: :quota
    end

    namespace :page_speed, path: "pagespeed" do
      # By query, since the page is named by a full URL and its device.
      get "history", to: "histories#show", as: :history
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

  # Reports on the app's own running, apart from the lists they read, so a
  # report's path can't be taken for a record's id.
  scope "monitoring" do
    resource :request_report, only: :show, path: "requests"
    resource :api_health_report, only: :show, path: "api-health"
    resource :sync_health_report, only: :show, path: "sync-health"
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

  # Keyed by list rather than an id, since each list has at most one setting
  # and resetting one deletes it.
  resources :list_layouts, only: %i[index edit update destroy], path: "settings/list-layouts", param: :list
  resources :saved_searches, only: %i[index create destroy], path: "settings/saved-searches"
  resources :push_subscriptions, only: %i[index create update destroy], path: "settings/notifications" do
    collection do
      delete :unsubscribe, path: "this-device"
      post :send_test, path: "test"
    end
  end

  root "dashboard#show"
end
