# encoding: UTF-8

# Has cards rather than columns, as there are no rows to sort or page.
class DashboardLayout < ScreenLayout
  KEY = "dashboard"

  # Years aside, as no span the dashboard is likely to open on has several.
  GRANULARITIES = %w[day week month].freeze

  Card = Data.define(:key, :label, :required)

  class << self
    def current
      find(KEY)
    end
  end

  # So a hidden card's figures needn't be loaded.
  def shows?(*keys)
    visible_keys.intersect?(keys.map(&:to_s))
  end

  # Nil unless chosen, so each chart can fit its bars to the period.
  def granularity
    setting&.granularity.presence_in(GRANULARITIES)
  end

  private

  def item_definitions(definition)
    definition.fetch(:cards)
  end

  def build_item(key, card)
    Card.new(key: key, label: card.fetch(:label), required: card[:required] == true)
  end

  def own_choices(choices)
    {granularity: choices[:granularity].to_s.presence_in(GRANULARITIES)}
  end

  def own_defaults
    {granularity: nil}
  end
end
