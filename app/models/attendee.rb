# Somebody who comes with a booking. The activity decides what is asked of each one.
class Attendee < ApplicationRecord
  include Sensitive
  include Booking::Piece

  AGES = {"adult" => 18..120, "minor" => 6..17, "infant" => 0..5}

  belongs_to :booking, inverse_of: :attendees
  # One that the family has saved. What is written here is a copy of that day.
  belongs_to :child, optional: true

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

  delegate :activity, to: :booking

  # The privacy policy promises it.
  ALLERGIES_KEPT = 30.days

  def self.forget_old = where.not(allergies: nil).joins(booking: :activity).merge(Activity.where(ends_at: ..ALLERGIES_KEPT.ago)).update_all(allergies: nil)

  # Nil for an age that nobody has.
  def self.category_at(age) = AGES.find { |_, ages| ages.cover? age }&.first

  def child? = category != "adult"
  def asked_age? = child? && !child_id && activity.asks?(:children)
  def asked_name? = !child_id && (activity.asks?(:photos) || asked_age?)
  def asked? = !child_id && (asked_name? || activity.asks?(:allergies))
  def price = activity.price_of(category)

  def stand_for(child)
    age = child.age(on: activity.day)
    assign_attributes child:, age:, category: self.class.category_at(age), **child.slice(:name, :allergies), photos_allowed: child.photos_allowed?
  end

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
