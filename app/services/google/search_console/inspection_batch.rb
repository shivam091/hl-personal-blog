# encoding: UTF-8

module Google
  module SearchConsole
    # Apart from what a batch does with each verdict, so every inspection
    # stops on the same errors and spends the day's quota the same way.
    module InspectionBatch
      INSPECT_URL = "https://searchconsole.googleapis.com/v1/urlInspection/index:inspect"
      # A refused token or an exhausted quota fails every URL alike, so the
      # run stops instead of spending the rest of the batch on the same error.
      MAX_CONSECUTIVE_ERRORS = 3

      def initialize(options = {})
        @limit = options.fetch(:limit, self.class::DEFAULT_LIMIT).to_i.clamp(1..)
        @site = options.fetch(:site) do
          Rails.application.credentials.dig(:google, :search_console_site)
        end
        @client = options.fetch(:client) do
          ApiClient.new(scope: SyncService::SCOPE)
        end
      end

      private

      def inspect_each(records, result, label)
        consecutive_errors = 0
        records.each do |record|
          yield record
          consecutive_errors = 0
        rescue ApiClient::Error => e
          result.errors << "#{label} of #{record.url}: #{e.message}"
          break if (consecutive_errors += 1) >= MAX_CONSECUTIVE_ERRORS
        end
      end

      def configured?(result)
        result.errors << ApiClient::NOT_CONFIGURED unless @client.configured?
        result.errors << "No Search Console site configured (credentials google.search_console_site)" if @site.blank?
        result.errors.empty?
      end

      def inspection_result_for(url)
        @client.post(INSPECT_URL, {inspectionUrl: url, siteUrl: @site}).fetch("inspectionResult", {})
      end
    end
  end
end
