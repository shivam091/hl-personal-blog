# encoding: UTF-8

module Yandex
  # An extended export Yandex was asked for. It takes minutes to hours to
  # prepare one, so it's kept here until it can be collected, and after that
  # to know which pages and days needn't be asked for again.
  class HistoryExport
    include Mongoid::Document

    # Apart from the blog's live database, so Yandex's copies can't crowd it
    # out of its storage (see config/mongoid.yml).
    store_in client: :yandex, collection: "yandex_history_exports"

    PENDING = "IN_PROGRESS"
    DONE = "SUCCESS"
    FAILED = "FAILED"
    STATES = {
      PENDING => "Being prepared",
      DONE => "Collected",
      FAILED => "Failed"
    }.freeze

    # Yandex gives this many days back, and the usual sync the newest ones.
    REACH = 550
    SYNCED_DAYS = 14

    field :task_id, type: String
    field :paths, type: Array, default: []
    # As text, since MongoDB keeps a date in a list as a time.
    field :days, type: Array, default: []
    field :state, type: String, default: PENDING
    field :requested_at, type: Time
    field :collected_at, type: Time
    field :row_count, type: Integer
    field :error, type: String

    index({task_id: 1}, {unique: true})
    index({state: 1, requested_at: -1})

    validates :task_id, :requested_at, presence: true

    scope :pending, -> { where(state: PENDING) }

    class << self
      def newest_day(today = Date.current)
        today - SYNCED_DAYS - 1
      end

      # What's been asked for by page, so no quota goes on it twice.
      def asked
        where(:state.ne => FAILED).only(:paths, :days).each_with_object(Hash.new do |all, path|
          all[path] = Set.new
        end) do |export, all|
          export.paths.each { |path| all[path].merge(export.days) }
        end
      end
    end

    def state_label
      STATES.fetch(state, state)
    end

    def from
      Date.iso8601(days.min)
    end

    def to
      Date.iso8601(days.max)
    end
  end
end
