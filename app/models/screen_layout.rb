# encoding: UTF-8

# Apart from ListLayout, so a screen without rows needn't carry sorting and
# paging it can't use. Saved choices are checked against
# config/list_layouts.yml on every read, so renaming or dropping an item
# there can't break a screen that was customized before.
class ScreenLayout
  # The picker's own spans, so a screen can open on any it offers.
  PERIODS = [*Period::PRESETS, :all_time].to_h do |preset|
    [preset.to_s, preset]
  end.freeze
  # Those needing dates or a country of their own can't be a default.
  COMPARES = (Period::COMPARES.keys - %w[custom country]).freeze

  attr_reader :key, :label, :route, :setting

  class << self
    # Read on every request rather than at boot, so editing the file shows up
    # without a restart; it's tiny, so this costs nothing.
    def definitions
      Rails.application.config_for(:list_layouts).stringify_keys.select do |_, definition|
        kind(definition) <= self
      end
    end

    def keys
      definitions.keys
    end

    def find(key)
      key = key.to_s
      definition = definitions.fetch(key) do
        raise Mongoid::Errors::DocumentNotFound.new(ScreenSetting, screen: key)
      end
      kind(definition).new(
        key,
        definition,
        ScreenSetting.where(screen: key).first
      )
    end

    # One query for every screen's setting, rather than one per screen.
    def all
      settings = ScreenSetting.where(:screen.in => keys).index_by(&:screen)
      definitions.map do |key, definition|
        kind(definition).new(key, definition, settings[key])
      end
    end

    private

    def kind(definition)
      definition.key?(:cards) ? DashboardLayout : ListLayout
    end
  end

  def initialize(key, definition, setting = nil)
    @key = key
    @label = definition.fetch(:label)
    @route = definition.fetch(:route)
    @over_period = definition[:period] == true
    @definitions = item_definitions(definition).to_h do |item_key, item|
      [item_key.to_s, build_item(item_key.to_s, item)]
    end
    @setting = setting
  end

  def customized?
    setting.present?
  end

  # Items added to the file since the setting was saved go last, shown, so a
  # new one is noticed rather than silently missing.
  def items
    saved = Array(setting&.order).filter_map do |item_key|
      @definitions[item_key]
    end
    saved | @definitions.values
  end

  def visible_items
    items.reject { |item| hidden?(item) }
  end

  def visible_keys
    visible_items.map(&:key)
  end

  def hidden_items
    items.select { |item| hidden?(item) }
  end

  def hidden?(item)
    !item.required && Array(setting&.hidden).include?(item.key)
  end

  # Each can open on a span of its own, as some are read by the week and others by the year.
  def period?
    @over_period
  end

  def default_period
    PERIODS.fetch(setting&.period.to_s) { Period::DEFAULT_DAYS }
  end

  def default_compare
    setting&.compare.presence_in(COMPARES) || Period::DEFAULT_COMPARE
  end

  def default_exclude
    setting&.exclude.presence_in(Period::EXCLUDES.keys)
  end

  def period_defaults
    {
      default_preset: default_period,
      default_compare: default_compare,
      default_exclude: default_exclude
    }
  end

  def period(params, **options)
    Period.new(params, **period_defaults, **options)
  end

  # Only known items and choices are kept, since the form posts whatever the
  # browser sends. A choice that matches the file's own defaults is dropped
  # rather than stored, so the screen keeps following the file and shows as
  # not customized.
  def save(choices)
    order = (Array(choices[:shown]) + Array(choices[:hidden])).map(&:to_s) & @definitions.keys
    order |= @definitions.keys
    hidden = (Array(choices[:hidden]).map(&:to_s) & order).reject do |item_key|
      @definitions[item_key].required
    end

    attributes = {
      order: order,
      hidden: hidden,
      period: (choices[:period].to_s.presence_in(PERIODS.keys) || Period::DEFAULT_DAYS.to_s if period?),
      compare: (choices[:compare].to_s.presence_in(COMPARES) || Period::DEFAULT_COMPARE if period?),
      exclude: (choices[:exclude].to_s.presence_in(Period::EXCLUDES.keys) if period?),
      **own_choices(choices)
    }
    return reset! if attributes == defaults

    @setting ||= ScreenSetting.new(screen: key)
    @setting.update!(attributes)
  end

  def reset!
    setting&.destroy
    @setting = nil
  end

  private

  def defaults
    {
      order: @definitions.keys,
      hidden: [],
      period: (Period::DEFAULT_DAYS.to_s if period?),
      compare: (Period::DEFAULT_COMPARE if period?),
      exclude: nil,
      **own_defaults
    }
  end
end
