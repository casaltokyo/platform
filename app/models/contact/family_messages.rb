# Whether somebody of a family gets the calendar of the Patufets and what is told about each session. Every adult of a
# family with children does, until they say that they do not want it.
module Contact::FamilyMessages
  extend ActiveSupport::Concern

  included do
    scope :hearing_of_patufets, -> { where(family_id: Child.select(:family_id), family_messages_stopped_at: nil).where.not(identity_id: nil) }
  end

  # What Postmark reports: whoever complains gets no more.
  def self.hear(data)
    Identity.find_by(email_address: data.fetch("Email"))&.contact&.stop_family_messages if data["Type"] == "SpamComplaint"
  end

  def stop_family_messages = with_lock { update! family_messages_stopped_at: Time.current unless family_messages_stopped_at }
  def take_family_messages = update!(family_messages_stopped_at: nil)
end
