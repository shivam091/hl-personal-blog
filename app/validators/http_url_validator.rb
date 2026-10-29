# encoding: UTF-8

# Leaves a blank URL to the presence validation, so it gets one message only.
class HttpUrlValidator < ActiveModel::EachValidator
  MESSAGE = "must be an http(s) URL"

  def validate_each(record, attribute, value)
    return if value.blank?

    uri = URI.parse(value)
    unless uri.is_a?(URI::HTTP) && uri.host.present?
      record.errors.add(attribute, MESSAGE)
    end
  rescue URI::InvalidURIError # includes URLs containing whitespace
    record.errors.add(attribute, MESSAGE)
  end
end
