# encoding: UTF-8

module Google
  module Analytics
    # Kept apart from other events because the blog sends every click on its
    # own content as one select_content event, and only content_type (the
    # contents, a related entry, a social profile) and content_id (the
    # heading, link or name) say what was clicked. GA fills both from its own
    # dimensions, so this report needs nothing registered.
    class SelectContentStat
      include Mongoid::Document
      include DailyStat

      EVENT = "select_content"

      field :page_path, type: String
      field :content_type, type: String
      field :content_id, type: String
      field :event_count, type: Integer, default: 0
      field :active_users, type: Integer, default: 0
      field :total_users, type: Integer, default: 0
      field :key_events, type: Integer, default: 0

      key_fields :page_path, :content_type, :content_id

      index({date: 1, page_path: 1, content_type: 1, content_id: 1}, {unique: true})
      # Every read is within a date range, so the range follows the match.
      # Types and ids are only searched by substring, which no index helps.
      index({page_path: 1, date: 1})

      validates :page_path, :content_type, :content_id, presence: true

      extend CountedAsEvents
    end
  end
end
