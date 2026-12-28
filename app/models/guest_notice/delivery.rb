# One notice for whoever made a booking, and what happened with it.
class GuestNotice::Delivery < ApplicationRecord
  belongs_to :guest_notice
  belongs_to :batch, class_name: "GuestNotice::Batch"
  belongs_to :booking

  include Mailing::Delivery

  scope :with_recipients, -> { includes(:booking) }

  alias_method :recipient, :booking

  # One address that mail does not reach would stop the whole batch.
  def wanted?
    booking.email_address.present? && guest_notice.still_true? && guest_notice.recipients.exists?(booking_id) && PostmarkGateway.reaches?(booking.email_address)
  end

  private

  def written = GuestMailer.with(notice: guest_notice, booking:).notice
end
