# encoding: UTF-8

module Google
  module SafeBrowsing
    # Every stored link on each run, since one request covers hundreds of
    # links and a site can be listed at any time. The Lookup API is for
    # non-commercial use, which a personal blog's admin is.
    class SyncService
      extend Callable

      FIND_URL = "https://safebrowsing.googleapis.com/v4/threatMatches:find"
      # The most URLs Google takes in one request.
      BATCH_SIZE = 500

      def initialize(client: KeyClient.new)
        @client = client
      end

      def call
        result = SyncResult.empty
        unless @client.configured?
          return result.tap { result.errors << KeyClient::NOT_CONFIGURED }
        end

        synced = SyncLock.hold("google/safe_browsing") do
          links.each_slice(BATCH_SIZE) do |batch|
            record(batch, threats(batch), result)
          end
        rescue KeyClient::Error => e
          result.errors << "Safe Browsing: #{e.message}"
        end

        unless synced
          result.errors << "Safe Browsing: another sync is already running, so this one was skipped"
        end

        result
      end

      private

      def links
        Mixpanel::OutboundLinks.urls
      end

      def threats(batch)
        response = @client.post(FIND_URL, {
          client: {clientId: "harshal-ladhe-backend", clientVersion: "1.0"},
          threatInfo: {
            threatTypes: LinkCheck::THREATS.keys,
            platformTypes: ["ANY_PLATFORM"],
            threatEntryTypes: ["URL"],
            threatEntries: batch.map { |url| {url: url} }
          }
        })
        Array(response["matches"]).each_with_object(Hash.new do |hash, url|
          hash[url] = []
        end) do |match, found|
          found[match.dig("threat", "url")] |= [match["threatType"]]
        end
      end

      def record(batch, found, result)
        now = Time.current
        existing = LinkCheck.where(:url.in => batch).index_by(&:url)
        batch.each do |url|
          check = existing[url] || LinkCheck.new(url: url)
          types = found.fetch(url, []).sort
          was_flagged = check.flagged?
          check.assign_attributes(
            threat_types: types,
            flagged_at: (types.any? ? (was_flagged ? check.flagged_at : now) : nil)
          )

          outcome = case
          when check.new_record? then :created
          when check.changed?    then :updated
          else                        :unchanged
          end

          check.checked_at = now

          if check.save
            result[outcome] += 1
          else
            result.errors << "#{url}: #{check.errors.full_messages.to_sentence}"
          end
        end
      end
    end
  end
end
