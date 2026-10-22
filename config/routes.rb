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

  # Keyed by list rather than an id, since each list has at most one setting
  # and resetting one deletes it.
  resources :list_layouts, only: %i[index edit update destroy], path: "settings/list-layouts", param: :list
  resources :saved_searches, only: %i[index create destroy], path: "settings/saved-searches"

  root "dashboard#show"
end
