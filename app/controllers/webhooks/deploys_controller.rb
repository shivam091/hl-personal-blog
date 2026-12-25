# encoding: UTF-8

module Webhooks
  class DeploysController < ApplicationController
    # The deploy posts without a session or a form's token; the shared secret
    # is what keeps anyone else from starting syncs.
    allow_unauthenticated_access
    skip_forgery_protection
    before_action :require_token

    # Accepted rather than ok, since a deploy shouldn't wait for the syncs.
    def create
      SyncAfterDeployJob.request
      head :accepted
    end

    private

    # Unset refuses everything, so a missing setting can't leave the endpoint
    # open. Compared in constant time, so the secret can't be guessed a
    # character at a time.
    def require_token
      expected = Rails.application.credentials.dig(:blog, :deploy_webhook_token).to_s
      given = authenticate_with_http_token { |token, _| token }.to_s
      return if expected.present? && ActiveSupport::SecurityUtils.secure_compare(given, expected)

      head :unauthorized
    end
  end
end
