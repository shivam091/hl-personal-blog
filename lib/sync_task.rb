# encoding: UTF-8

# So every sync's rake task is recorded, reports and fails the same way.
# Synchronous on purpose: the task's process exits when it's done, which
# would drop a job queued in memory.
module SyncTask
  class << self
    def run(label, kind, **attributes, &sync)
      result = SyncRequest.track(kind, trigger: "rake", **attributes, &sync)
      puts "#{label}: #{result.summary}"
      result.errors.each { |error| warn "  #{error}" }
      exit 1 if result.failed?
    end
  end
end
