# encoding: UTF-8

require "csv"

module Brave
  # Only this app's own yes or no and its dates, since Brave's API terms forbid
  # storing anything of the search results themselves.
  class PageStatus
    include Mongoid::Document

    # In the blog's own database, as a few short fields a page can't crowd it
    # the way the other engines' copies would.
    store_in collection: "brave_page_statuses"

    STATES = {
      due: "Not submitted",
      changed: "Changed since submitted",
      removed: "Removed, not submitted",
      submitted: "Submitted",
      removal_sent: "Removal submitted",
      in_brave: "Already in Brave",
      gone: "Removed, never in Brave"
    }.freeze
    DUE = %i[due changed removed].freeze
    SENT = %i[submitted removal_sent].freeze

    belongs_to :sitemap_page

    # Nil until checked, so a page never looked for isn't taken as missing.
    field :found, type: Boolean
    field :checked_at, type: Time
    field :submitted_at, type: Time

    index({sitemap_page_id: 1}, {unique: true})

    class << self
      def page_ids(found:)
        where(found: found).distinct(:sitemap_page_id)
      end

      def checked_page_ids
        where(:found.ne => nil).distinct(:sitemap_page_id)
      end

      # A page Brave found by itself isn't due, as the form is one page at a
      # time and best spent on those it's missing.
      def state(modified, removed, status)
        submitted = status&.submitted_at
        if removed
          return :removal_sent if submitted && submitted >= removed

          submitted || status&.found ? :removed : :gone
        elsif submitted
          modified && modified > submitted ? :changed : :submitted
        else
          status&.found ? :in_brave : :due
        end
      end

      # Worked out here, as MongoDB can't compare a page's dates with those of
      # a document in another collection.
      def page_ids_in(states)
        statuses = all.index_by(&:sitemap_page_id)
        SitemapPage.pluck(:_id, :last_modified_at, :removed_from_sitemap_at)
          .filter_map { |id, modified, removed| id if states.include?(state(modified, removed, statuses[id])) }
      end

      # Most read first, since a page missing from Brave costs most there.
      def due_pages(limit)
        pages = SitemapPage.where(:_id.in => page_ids_in(DUE)).to_a
        paths = pages.to_h { |page| [page.id, IndexCoverage.path_of(page.url)] }
        views = PageView.where(:_id.in => paths.values.compact).pluck(:_id, :visitor_count).to_h
        pages.map { |page| [page, views[paths[page.id]].to_i] }.sort_by { |page, count| [-count, page.url] }.first(limit)
      end

      def record(page, **fields)
        where(sitemap_page_id: page.id).find_one_and_update({"$set" => fields}, upsert: true)
      end

      def mark_submitted(pages, at: Time.current)
        pages.each { |page| record(page, submitted_at: at) }.size
      end

      def to_csv(pages)
        pages = pages.to_a
        statuses = where(:sitemap_page_id.in => pages.map(&:id)).index_by(&:sitemap_page_id)
        CSV.generate do |csv|
          csv << ["URL", "In Brave", "Checked", "Submission", "Submitted"]
          pages.each do |page|
            status = statuses[page.id]
            csv << [page.url, {true => "Found", false => "Not found"}.fetch(status&.found, "Not checked"), status&.checked_at&.utc&.iso8601,
              STATES.fetch(state(page.last_modified_at, page.removed_from_sitemap_at, status)), status&.submitted_at&.utc&.iso8601]
          end
        end
      end
    end
  end
end
