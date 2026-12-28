# Somebody who comes with a booking. The activity decides what is asked of each one.
class Attendee < ApplicationRecord
  include Sensitive
  include Booking::Piece

  AGES = {"adult" => 18..120, "minor" => 6..17, "infant" => 0..5}

  belongs_to :booking, inverse_of: :attendees
  belongs_to :ticket_code, optional: true

  sensitive :name, :allergies

  normalizes :name, with: Contact::TIDY
  normalizes :allergies, with: -> { it.strip.presence }

  validates :category, inclusion: AGES.keys
  validates :name, length: {maximum: 100}
  validates :allergies, length: {maximum: 1000}
  validates :age, numericality: {only_integer: true}, allow_nil: true
  validates :age, inclusion: {in: ->(attendee) { AGES.fetch(attendee.category) }}, allow_nil: true, if: -> { AGES.key? category }
  validates :name, presence: true, on: :answers, if: :asked_name?
  validates :age, presence: true, on: :answers, if: :asked_age?

  scope :using_a_code, -> { where.not(ticket_code_id: nil).where(cancelled_at: nil).joins(:booking).merge(Booking.where.not(state: Booking::OVER)) }

  delegate :activity, to: :booking

  # The privacy policy promises it.
  ALLERGIES_KEPT = 30.days

  def self.forget_old = where.not(allergies: nil).joins(booking: :activity).merge(Activity.where(ends_at: ..ALLERGIES_KEPT.ago)).update_all(allergies: nil)

  def child? = category != "adult"
  def asked_age? = child? && activity.asks?(:children)
  def asked_name? = activity.asks?(:photos) || asked_age?
  def asked? = asked_name? || activity.asks?(:allergies)
  def full_price = activity.price_of(category)
  def price = ticket_code ? ticket_code.price_instead_of(full_price) : full_price

  def keep_what_is_asked
    self.name = nil unless asked_name?
    self.age = nil unless asked_age?
    self.allergies = nil unless activity.asks?(:allergies)
    self.photos_allowed = (photos_answer if activity.asks?(:photos))
  end

  private

  # For a child, no answer is a no.
  def photos_answer = child? ? !!photos_allowed : photos_allowed
end
