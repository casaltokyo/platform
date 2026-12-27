module QueryCount
  private

  # Also those answered from memory: one for each record is one too many.
  def queries(&)
    count = 0
    counter = ->(event) { count += 1 unless event.payload[:name].in?(["SCHEMA", "TRANSACTION"]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end
end
