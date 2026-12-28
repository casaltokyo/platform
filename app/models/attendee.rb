# Somebody who comes with a booking. The activity decides what is asked of each one.
class Attendee < ApplicationRecord
  include Sensitive
  include Booking::Piece

  AGES = {"adult" => 18..120, "minor" => 6..17, "infant" => 0..5}

  belongs_to :booking, inverse_of: :attendees
  # One that the family has saved. What is written here is a copy of that day.
  belongs_to :child, optional: true
  belongs_to :ticket_code, optional: true
  has_many :access_records, dependent: :delete_all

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

  def self.forget_old_allergies = where.not(allergies: nil).joins(booking: :activity).merge(Activity.where(ends_at: ..ALLERGIES_KEPT.ago)).update_all(allergies: nil)

  # That somebody came stays, for the numbers of the activity, and nothing says who it was. Whether that person could
  # be in photos stays too: a photo of that day still has somebody in it who did not want to. Of a saved child it is what
  # the family said last, which the copy does not know.
  def self.forget
    AccessRecord.where(attendee: all).delete_all
    saved, allowed = where.not(child_id: nil), Child.where(photos_allowed: true)
    saved.where(child: allowed).update_all photos_allowed: true
    saved.where.not(child: allowed).update_all photos_allowed: false
    update_all name: nil, allergies: nil, age: nil, child_id: nil, updated_at: Time.current
  end

  # Nil for an age that nobody has.
  def self.category_at(age) = AGES.find { |_, ages| ages.cover? age }&.first

  def child? = category != "adult"
  def asked_age? = child? && !child_id && activity.asks?(:children)
  def asked_name? = !child_id && (activity.asks?(:photos) || asked_age?)
  def asked? = !child_id && (asked_name? || activity.asks?(:allergies))
  def full_price = activity.price_of(category)
  def price = ticket_code ? ticket_code.price_instead_of(full_price) : full_price

  def stand_for(child)
    age = child.age(on: activity.day)
    assign_attributes child:, age:, category: activity.category_of(child), **child.slice(:name, :allergies), photos_allowed: child.photos_allowed?
  end

  # What whoever looks after them has to know. Of a saved child it is what the family says now, and not the copy, for as
  # long as the copy is kept.
  def allergies_now = child ? (child.allergies unless activity.ends_at.before?(ALLERGIES_KEPT.ago)) : allergies
  def photos_now = child ? child.photos_allowed? : photos_allowed

  def keep_what_is_asked
    return if child_id

    self.name = nil unless asked_name?
    self.age = nil unless asked_age?
    self.allergies = nil unless activity.asks?(:allergies)
    self.photos_allowed = (photos_answer if activity.asks?(:photos))
  end

  private

  # For a child, no answer is a no.
  def photos_answer = child? ? !!photos_allowed : photos_allowed
end
