# encoding: UTF-8

# So every form that takes a range of days refuses the same mistakes, with a
# model's validations rather than each controller's own checks.
module DateRangeForm
  extend ActiveSupport::Concern
  include ActiveModel::Model
  include ActiveModel::Attributes

  included do
    attribute :from, :date
    attribute :to, :date

    validate :dates_must_be_valid
    validate :to_must_not_precede_from
  end

  private

  # A date that doesn't parse becomes nil, which would otherwise read as
  # "left blank" when it was actually mistyped.
  def dates_must_be_valid
    %i[from to].each do |name|
      next if public_send(name)

      errors.add(name, @attributes[name.to_s].value_before_type_cast.present? ? "is not a valid date" : :blank)
    end
  end

  def to_must_not_precede_from
    errors.add(:to, "can't be before the start date") if from && to && to < from
  end
end
