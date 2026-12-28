# The mails of a notice that leave in one request.
class GuestNotice::Batch < ApplicationRecord
  include Mailing::Batch

  belongs_to :guest_notice
  has_many :deliveries, class_name: "GuestNotice::Delivery", dependent: :delete_all

  # Not one of the newsletter: whoever left that still gets what is about their own booking.
  def stream = PostmarkGateway::ORDINARY_STREAM
  # Whoever has a booking has to know also while the part is off.
  def part = nil

  private

  def for_everybody? = guest_notice.for_everybody?
  def to_write = deliveries.waiting.includes(:batch, contact: :identity, guest_notice: {activity: %i[live_editions venue]}, booking: [:attendees, :products, {activity: %i[live_editions venue]}, {payments: :refunds}])
end
