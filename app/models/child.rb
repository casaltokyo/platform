# A child of a family of the Casal Patufet.
class Child < ApplicationRecord
  include Sensitive

  has_settings :name, :birth_date, :allergies, :photos_allowed

  # Nothing uses it any more, and a later version can take the column away.
  self.ignored_columns += ["lock_version"]

  belongs_to :family

  invented_with :family
  has_many :access_records, dependent: :delete_all
  has_many :attendees, dependent: :nullify

  attribute :birth_date, :date
  sensitive :name, :birth_date, :allergies

  normalizes :name, with: -> { it.squish }
  normalizes :allergies, with: -> { it.strip.presence }

  validates :name, presence: true, length: {maximum: 100}
  validates :allergies, length: {maximum: 1000}
  validates :birth_date, comparison: {less_than_or_equal_to: -> { Date.current }}, allow_nil: true

  before_save -> { self.photos_answered_at = (Time.current unless photos_allowed.nil?) }, if: :photos_allowed_changed?

  # What was copied when the child came somewhere goes with it.
  before_destroy -> { attendees.forget }, prepend: true
  before_destroy :stay_while_expected, prepend: true

  # When the family writes it, and not the board.
  validates :birth_date, presence: true, on: :family
  validate -> { errors.add :base, :already_saved if saved_already? }, on: :family, if: :new_record?

  def self.oldest_first = all.sort_by { [it.birth_date || Date.current, it.name] }

  # What a parent sends. The page shows the errors of the child, so it is told there that somebody else has changed it.
  def save_from_family(attributes, read:)
    save_settings(attributes, read:, by: nil, context: :family).tap { errors.add :base, :changed_meanwhile if saved_meanwhile }
  end

  # Whoever looks after a session has to know who comes.
  def self.expected = where(id: Attendee.where(cancelled_at: nil, booking: Booking.pending.merge(Activity.not_cancelled)).select(:child_id))

  def photos_allowed? = photos_allowed == true

  def age(on: Date.current)
    return unless birth_date

    on.year - birth_date.year - ((on < birth_date.next_year(on.year - birth_date.year)) ? 1 : 0)
  end

  private

  def stay_while_expected
    return if self.class.expected.where(id:).none?

    errors.add :base, :booked, message: I18n.t("gestio.children.booked", locale: :ca)
    throw :abort
  end

  # Two rows of one child could both be signed up for a session. Read in this way nothing is written down, because
  # nobody gets to see it.
  def saved_already?
    family.children.reject(&:new_record?).any? { it[:birth_date] == self[:birth_date] && Contact.fold(it[:name]) == Contact.fold(self[:name]) }
  end
end
