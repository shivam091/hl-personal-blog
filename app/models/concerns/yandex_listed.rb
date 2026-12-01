# encoding: UTF-8

# Yandex gives these only as they stand now, so a row it stops giving is
# dated rather than deleted: what was wrong stays on record without showing
# as wrong still.
module YandexListed
  extend ActiveSupport::Concern

  included do
    field :unlisted_on, type: Date

    scope :listed, -> { where(unlisted_on: nil) }
  end
end
