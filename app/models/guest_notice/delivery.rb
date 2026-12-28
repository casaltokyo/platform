# One notice for whoever made a booking or for somebody of a family, and what happened with it.
class GuestNotice::Delivery < ApplicationRecord
  belongs_to :guest_notice
  belongs_to :batch, class_name: "GuestNotice::Batch"
  belongs_to :booking, optional: true
  # Without either, the person was deleted from the contacts.
  belongs_to :contact, optional: true

  include Mailing::Delivery

  scope :with_recipients, -> { includes(:booking, contact: :identity) }

  def recipient = booking || contact

  # One address that mail does not reach would stop the whole batch.
  def wanted?
    recipient&.email_address.present? && guest_notice.still_true? && still_theirs? && PostmarkGateway.reaches?(recipient.email_address)
  end

  private

  def still_theirs? = booking ? guest_notice.recipients.exists?(booking_id) : guest_notice.families.exists?(contact_id)

  def written = booking ? GuestMailer.with(notice: guest_notice, booking:).notice : FamilyMailer.with(notice: guest_notice, contact:).notice
end
