# A child of a family of the Casal Patufet.
class Child < ApplicationRecord
  include Sensitive

  has_settings :name, :birth_date, :allergies, :photos_allowed

  # Nothing uses it any more, and a later version can take the column away.
  self.ignored_columns += ["lock_version"]

  belongs_to :family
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

  # When the family writes it, and not the board.
  validates :birth_date, presence: true, on: :family

  def self.oldest_first = all.sort_by { [it.birth_date || Date.current, it.name] }

  # What a parent sends. False, with an error, when somebody else changed the child since the form was opened with read.
  # The form then shows what there is now, in saved_meanwhile, and the next click saves.
  def save_from_family(attributes, read:)
    transaction do
      lock!
      @stored = self.class.find(id)
      assign_attributes attributes
      next save(context: :family) if settings_unlike(@stored).none? || !@stored.changed_since?(read)

      @saved_meanwhile = @stored
      errors.add :base, :changed_meanwhile
      false
    end
  end

  def photos_allowed? = photos_allowed == true

  def age(on: Date.current)
    return unless birth_date

    on.year - birth_date.year - ((on < birth_date.next_year(on.year - birth_date.year)) ? 1 : 0)
  end
end
