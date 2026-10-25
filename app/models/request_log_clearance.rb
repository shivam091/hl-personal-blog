# encoding: UTF-8

# Logs share the blog's live database and its storage quota, so old ones are
# cleared on demand rather than on a fixed schedule.
class RequestLogClearance
  include DateRangeForm

  # So a developer's own requests can be cleared without touching production's logs
  # from the same days.
  attribute :local_only, :boolean, default: false

  # Whole days in the app's time zone (IST), the one logs are shown in, so
  # picking one day clears exactly the logs listed under it.
  def scope
    logs = RequestLog.where(created_at: from.in_time_zone.beginning_of_day..to.in_time_zone.end_of_day)
    local_only ? logs.local : logs
  end

  # Clearing can take a while on a big range, so it runs after the response
  # instead of holding it up.
  def enqueue
    ClearRequestLogsJob.perform_later(from.iso8601, to.iso8601, local_only: local_only)
  end
end
