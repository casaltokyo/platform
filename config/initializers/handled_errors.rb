# An error that the code handles and goes on from would otherwise be told to nobody.
class HandledErrorLog
  def report(error, handled:, **)
    Rails.logger.error "Handled: #{Incident.describe error}" if handled
  end
end

Rails.error.subscribe HandledErrorLog.new
