# encoding: UTF-8

module Mixpanel
  # An issue is only worth keeping until it's fixed, which no schedule can
  # tell, so each kind is cleared by hand. A form object so the date range is
  # validated like any model.
  class IssueClearance
    include ActiveModel::Model
    include ActiveModel::Attributes

    KINDS = {"rage_click" => Event::RAGE_CLICK, "dead_click" => Event::DEAD_CLICK, "js_error" => Event::JS_ERROR}.freeze

    attribute :kind, :string
    attribute :from, :date, default: -> { Date.current.prev_quarter.beginning_of_quarter }
    attribute :to, :date, default: -> { Date.current.prev_quarter.end_of_quarter }

    validates :kind, inclusion: {in: KINDS.keys}
    validate :dates_must_be_valid
    validate :to_must_not_precede_from

    # By the day Mixpanel filed an event under, the one the report's period
    # goes by, so clearing a day empties exactly what the report showed for
    # it.
    def scope
      Event.where(name: KINDS.fetch(kind), date: from..to)
    end

    # Sessions keep their own issue counts, so the ones the events belonged
    # to are rebuilt rather than left counting what's gone.
    def clear
      sessions = scope.distinct(:session_id)
      deleted = scope.delete_all
      Session.rebuild(sessions)
      deleted
    end

    private

    # A date that doesn't parse becomes nil, which would otherwise read as
    # "left blank" when it was actually mistyped.
    def dates_must_be_valid
      %i[from to].each do |name|
        next if public_send(name)

        errors.add(name, raw(name).present? ? "is not a valid date" : :blank)
      end
    end

    def to_must_not_precede_from
      errors.add(:to, "can't be before the start date") if from && to && to < from
    end

    def raw(name)
      @attributes[name.to_s].value_before_type_cast
    end
  end
end
