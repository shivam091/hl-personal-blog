# encoding: UTF-8

module Bing
  # Kept a page at a time, so a refused one is sent again rather than taken as
  # done.
  class IndexNowPage
    include Mongoid::Document

    # Apart from the blog's live database, so Bing's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :bing, collection: "bing_index_now_pages"

    belongs_to :sitemap_page

    # When IndexNow last accepted the page, so one changed after that, or
    # refused since, is sent again.
    field :submitted_at, type: Time
    field :attempted_at, type: Time
    field :status, type: Integer
    # Kept until a later submission is accepted, so a refusal stays in view.
    field :error, type: String

    index({sitemap_page_id: 1}, {unique: true})
    index({error: 1})

    scope :refused, -> { where(:error.ne => nil) }

    class << self
      # Worked out here rather than in a query, since the pages are in the
      # blog's database and MongoDB can't compare fields across databases.
      def waiting_page_ids
        sent = pluck(:sitemap_page_id, :submitted_at, :error).to_h do |id, submitted, error|
          [id, (submitted unless error)]
        end
        SitemapPage.pluck(:_id, :last_modified_at, :removed_from_sitemap_at).filter_map do |id, modified, removed|
          submitted = sent[id]
          id if submitted.nil? || [modified, removed].any? do |time|
            time && time > submitted
          end
        end
      end

      def waiting_pages
        SitemapPage.where(:_id.in => waiting_page_ids)
      end

      def refused_page_ids
        refused.distinct(:sitemap_page_id)
      end

      # A day is IST's, as dates are everywhere here.
      def pages_for(ids: nil, since: nil, every: false)
        return SitemapPage.where(:_id.in => ids) if ids.present?
        # Removed pages go once, as waiting ones, not with every send after.
        return SitemapPage.in_sitemap if every
        return waiting_pages unless since

        day = since.to_date.in_time_zone.beginning_of_day
        SitemapPage.any_of({:last_modified_at.gte => day}, {:removed_from_sitemap_at.gte => day})
      end

      # Upserted, since a page sent the first time has no answer to update.
      def record(pages, **fields)
        now = Time.current
        collection.bulk_write(pages.map do |page|
          {
            update_one: {
              filter: {sitemap_page_id: page.id},
              update: {"$set" => {attempted_at: now, **fields}},
              upsert: true
            }
          }
        end)
      end

      # The answer alone isn't enough, since a page can change or be removed
      # after it was accepted.
      def state(page, sent)
        submitted = sent&.submitted_at
        if sent&.error.present? then :refused
        elsif page.removed_from_sitemap_at
          if submitted && submitted >= page.removed_from_sitemap_at
            :removal_sent
          else
            :removed
          end
        elsif submitted.nil? then :not_sent
        elsif page.last_modified_at && page.last_modified_at > submitted then :changed
        else :accepted
        end
      end
    end
  end
end
