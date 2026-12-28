# encoding: UTF-8

# Request logs, external calls and sync requests share the blog's live database
# and its storage quota, so they're read once a week and then cleared.
class MonitoringReview
  def initialize(until_time: Time.zone.now)
    @until_time = until_time
  end

  def since
    @since ||= (@until_time - 7.days).beginning_of_day
  end

  def until_time
    @until_time
  end

  def requests
    RequestLog.where(created_at: since..@until_time)
  end

  def server_errors
    requests.where(:status.gte => 500)
  end

  def external_calls
    ExternalCall.where(created_at: since..@until_time)
  end

  def failed_external_calls
    external_calls.any_of({status: nil}, {:status.gte => 400})
  end

  def syncs
    SyncRequest.where(created_at: since..@until_time)
  end

  def problem_syncs
    syncs.where(:status.in => %w[failed partial])
  end

  def clean?
    server_errors.none? && failed_external_calls.none? && problem_syncs.none?
  end

  class << self
    # Before today, so the whole of Sunday goes and nothing from Monday is lost
    # when GitHub starts the run late.
    def clear_before
      Time.zone.today.beginning_of_day
    end

    def clear
      {
        request_logs: RequestLog.where(:created_at.lt => clear_before).delete_all,
        external_calls: ExternalCall.where(:created_at.lt => clear_before).delete_all,
        sync_requests: clearable_syncs.sum(&:delete_all)
      }
    end

    # A day more than the rest, as Monday's sync digest goes out after the clear
    # and still has Sunday's syncs to report.
    def clear_syncs_before
      clear_before - 1.day
    end

    # Each kind keeps its last completed run and any after it, as "Last synced"
    # and the alert for a sync that keeps failing are read from them.
    def clearable_syncs
      current = SyncRequest::KINDS.keys.filter_map do |kind|
        completed = SyncRequest.last_completed(kind)
        if completed
          SyncRequest.where(
            kind: kind,
            :created_at.lt => [clear_syncs_before, completed.created_at].min
          )
        end
      end
      current << SyncRequest.where(
        :kind.nin => SyncRequest::KINDS.keys,
        :created_at.lt => clear_syncs_before
      )
    end
  end
end
