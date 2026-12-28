# An answer that left and came back, because the address does not exist.
module Message::PostmarkReports
  def self.hear(data)
    return unless data["Type"] == "HardBounce"

    dispatch = Message::Dispatch.find_by(message_id: data.dig("Metadata", "answer")) or return
    # The worker that sent it has not written so yet. The report comes again.
    raise ApplicationGateway::Unavailable, "The answer is still leaving" if dispatch.in_progress?

    dispatch.came_back if dispatch.done?
  end
end
