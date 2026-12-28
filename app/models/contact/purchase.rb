# What a contact bought or signed up for, here or in the site before this one, as the page of the contact lists it.
class Contact::Purchase < Data.define(:record, :at)
  class << self
    def of(contact)
      bookings = contact.bookings.where(state: %w[confirmed cancelled]).includes(:attendees, :products, activity: :current_editions, payments: :refunds)
      sales = contact.past_sales.includes(payments: :refunds)
      packs = contact.lesson_packs.where.not(paid_at: nil).where.associated(:payments).distinct.includes(payments: :refunds)
      [*bookings.map { new(record: it, at: it.confirmed_at || it.created_at) }, *packs.map { new(record: it, at: it.paid_at) }, *sales.map { new(record: it, at: it.sold_at) }].sort_by(&:at).reverse
    end
  end

  delegate :name_for_board, to: :record

  def activity = (record.activity if booking?)
  def cancelled? = booking? && record.cancelled?
  def unpaid? = booking? && record.unpaid?
  def paid = payments.sum(&:amount)
  def returned = payments.sum(&:refunded)

  private

  def booking? = record.is_a?(Booking)
  def payments = record.payments.select(&:money_succeeded?)
end
