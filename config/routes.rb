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

  # Their ids are page slugs like "/post/x" (and "/" for the home page), so
  # the slashes are escaped into one segment and dots don't start a format.
  resources :page_views, only: %i[index show], path: "page-views", constraints: {id: /.+/}
  resources :page_likes, only: %i[index show], path: "page-likes", constraints: {id: /.+/}
  resources :newsletter_subscribers, only: %i[index show destroy], path: "newsletter-subscribers"
  resources :messages, only: %i[index show]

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

  root "dashboard#show"
end
