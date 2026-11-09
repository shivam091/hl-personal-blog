# encoding: UTF-8

module Google
  module SearchConsole
    # So every Search Console breakdown is keyed and measured the same way
    # and one breakdown can be read against another row for row.
    module Performance
      extend ActiveSupport::Concern

      # Search Console reports each results surface separately, and their
      # figures overlap nowhere, so a row belongs to exactly one.
      SEARCH_TYPES = %w[web webMultimodal image video news discover googleNews].freeze
      # Discover and Google News aren't searched, and Google withholds
      # multimodal queries (it refuses to group them by query at all).
      QUERYLESS_TYPES = %w[discover googleNews webMultimodal].freeze

      # Position is weighted by impressions, as Search Console averages it, so
      # a day with one impression can't drag a period's average about. Only
      # over rows that have one, since Discover's come without and are stored
      # as zero, better than any real position.
      GROUP_SUMS = {
        clicks: "$clicks",
        impressions: "$impressions",
        weighted_position: {"$multiply" => [{"$ifNull" => ["$position", 0]}, "$impressions"]},
        positioned_impressions: {"$cond" => [{"$gt" => ["$position", 0]}, "$impressions", 0]}
      }.freeze
      GROUP_DERIVED = {
        "ctr" => {"$cond" => [{"$gt" => ["$impressions", 0]}, {"$divide" => ["$clicks", "$impressions"]}, 0]},
        "position" => {"$cond" => [{"$gt" => ["$positioned_impressions", 0]}, {"$divide" => ["$weighted_position", "$positioned_impressions"]}, nil]}
      }.freeze

      class Total < GroupedScope::Row
        # Read back as a time at midnight UTC, which isn't how a day is shown.
        def date
          self[:date]&.to_date
        end

        def clicks
          self[:clicks].to_i
        end

        def impressions
          self[:impressions].to_i
        end

        def ctr
          self[:ctr].to_f
        end

        def position
          self[:position]&.to_f
        end
      end

      included do
        # Apart from the blog's live database, so Google's copies can't crowd it
        # out of its storage (see config/mongoid.yml). Before Bucketed, so each
        # model's bucket is stored beside it.
        store_in client: :google

        include DailyStat
        include Bucketed

        field :search_type, type: String, default: "web"
        field :page, type: String
        # The blog names pages by path, so this is what the two sources join on.
        field :page_path, type: String
        field :clicks, type: Integer, default: 0
        field :impressions, type: Integer, default: 0
        field :ctr, type: Float, default: 0.0
        field :position, type: Float

        validates :search_type, inclusion: {in: SEARCH_TYPES}

        # Search Console counts a result once for the whole site but once per
        # page shown in it when split by page, so the two kinds of total
        # differ and are stored side by side: without a page for the site's.
        scope :site_wide, -> { where(page: nil) }
        scope :per_page, -> { where(:page.ne => nil) }
      end

      class_methods do
        # Only fields matched exactly get an index of their own, and only a
        # report stored by page gets one for its pages, since each index
        # slows the sync's writes.
        def breakdown(*fields, filtered: fields, per_page: true, layout: Bucketed::Days.new)
          key_fields :search_type, :page, *fields
          bucketed(fields, layout: layout, filtered: filtered, per_page: per_page)
        end

        def grouped(criteria, by:)
          GroupedScope.new(
            criteria,
            keys: by,
            sums: GROUP_SUMS,
            derived: GROUP_DERIVED,
            row_class: Total
          )
        end
      end
    end
  end
end
