# encoding: UTF-8

# A form object, so the day is validated like any model's.
class IndexNowSubmission
  include ActiveModel::Model
  include ActiveModel::Attributes

  PAGES = %w[waiting since every].freeze

  attribute :pages, :string, default: "waiting"
  attribute :since, :date

  validates :pages, inclusion: {in: PAGES}
  validate :since_must_be_a_past_date, if: :since?

  def since?
    pages == "since"
  end

  def scope
    Bing::IndexNowPage.pages_for(since: (since if since?), every: pages == "every")
  end

  # The day is kept on the sync request, so running it again sends the same
  # pages; every page isn't, so that one runs again as the waiting pages.
  def enqueue
    request = SyncRequest.create!(
      kind: "index_now",
      trigger: "admin",
      from_date: (since if since?)
    )
    IndexNowSubmitJob.perform_later(since: (since.iso8601 if since?), every: pages == "every", request_id: request.id.to_s)
  end

  private

  # A date that doesn't parse becomes nil, which would otherwise read as
  # "left blank" when it was actually mistyped.
  def since_must_be_a_past_date
    if since.nil?
      errors.add(:since, @attributes["since"].value_before_type_cast.present? ? "is not a valid date" : :blank)
    elsif since > Date.current
      errors.add(:since, "can't be in the future")
    end
  end
end
