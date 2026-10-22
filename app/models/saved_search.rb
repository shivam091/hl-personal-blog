# encoding: UTF-8

# A list's search, tab and sort under a name, so a view used often is one
# click rather than a form refilled each time. Kept apart from the list's
# layout, so resetting the layout doesn't lose them.
class SavedSearch
  include Mongoid::Document

  field :list, type: String
  field :name, type: String
  # As a query string, re-read through Rack on the way out, so a stored
  # value can't steer url_for to another host or controller.
  field :query, type: String

  index({list: 1, name: 1}, unique: true)

  NAME_LENGTH = 2..40
  # Only change how a list is ordered or paged, so a search of nothing but
  # these would just be the whole list under another name.
  UNFILTERED_PARAMS = %w[sort direction page].freeze

  validates :list, presence: true, inclusion: {in: ->(_) { lists.keys }}, reduce: true
  validates :name, presence: true, length: {in: NAME_LENGTH}, uniqueness: {scope: :list}, reduce: true
  validates :query, presence: true, length: {maximum: 2_000}, reduce: true
  validate :query_filters_the_list

  before_validation { self.name = name.to_s.squish }

  List = Data.define(:key, :label, :route)

  class << self
    # Read on every request, like the layouts, so editing a file shows up
    # without a restart.
    def lists
      layouts = ListLayout.definitions.to_h do |key, definition|
        [key, List.new(key, definition.fetch(:label), definition.fetch(:route))]
      end
      others = Rails.application.config_for(:saved_search_lists).to_h do |key, definition|
        [key.to_s, List.new(key.to_s, definition.fetch(:label), definition.fetch(:route))]
      end
      layouts.merge(others)
    end

    def list_for(controller_path:, layout: nil)
      return layout.key if layout

      Rails.application.config_for(:saved_search_lists).find do |_key, definition|
        definition[:controller] == controller_path
      end&.first&.to_s
    end

    def for(list)
      where(list: list).order(name: :asc)
    end
  end

  def params
    Rack::Utils.parse_nested_query(query).select do |_key, value|
      value.is_a?(String)
    end
  end

  def to_s
    name
  end

  def filtered?
    params.except(*UNFILTERED_PARAMS).values.any?(&:present?)
  end

  private

  def query_filters_the_list
    if query.present? && !filtered?
      errors.add(:base, "apply at least one filter first")
    end
  end
end
