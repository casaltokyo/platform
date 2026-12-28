# An answer that left and came back, because the address does not exist.
module Message::PostmarkReports
  def self.hear(data)
    return unless data["Type"] == "HardBounce"

    Message::Dispatch.done.find_by(message_id: data.dig("Metadata", "answer"))&.came_back
  end
end
