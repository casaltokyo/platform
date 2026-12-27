module EdgePurges
  private

  # The tags of each request to Cloudflare, without the letter of the environment.
  def purges = Fake::CloudflareGateway.sent.map { |call| call[:body][:tags].map { it.delete_prefix "t-" } }

  # Lets time pass second by second. The jobs run when they are due, and once a minute the one that
  # looks for unfinished work.
  def let_pass(duration)
    duration.to_i.times do
      travel 1.second
      UnfinishedWorkJob.perform_later if Time.current.sec.zero?
      run_due_jobs
    end
  end

  def run_due_jobs
    perform_enqueued_jobs(at: Time.current) while enqueued_jobs.any? { it["scheduled_at"].nil? || Time.zone.parse(it["scheduled_at"]) <= Time.current }
  end
end
