# encoding: UTF-8

# Clicks and impressions take turns on a chart, since impressions run far above
# clicks and would flatten them on a shared axis. Kept in the URL like any list
# state, so picking another period keeps the figure chosen.
class ChartFigure
  CHOICES = {"Clicks" => "clicks", "Impressions" => "impressions"}.freeze

  class << self
    # A param per card, so switching one leaves the others on its page alone.
    def for_cards(params, cards)
      cards.index_with { |card| new(params, param: :"#{card}_figure") }
    end
  end

  attr_reader :key, :param

  def initialize(params, param:)
    @param = param
    @key = params[param].presence_in(CHOICES.values) || CHOICES.values.first
  end

  def query
    key == CHOICES.values.first ? {} : {param => key}
  end

  def field
    key.to_sym
  end

  def label
    CHOICES.key(key)
  end

  def unit
    key.singularize
  end
end
