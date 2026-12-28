# A line of the plan of an activity or of a manual, such as a supplier. Its owner is Planned.
module PlanPiece
  extend ActiveSupport::Concern

  LONGEST_NAME = 200

  included do
    belongs_to :owner, polymorphic: true

    normalizes :name, with: -> { it.squish.presence }
    normalizes :note, with: -> { it.strip.presence }

    before_validation -> { self.test_data = owner.test_data }, on: :create

    validates :name, presence: true, length: {maximum: LONGEST_NAME}
    validates :note, length: {maximum: 1_000}
    # The name is what an activity, its manual and its expenses know it by.
    validate -> { errors.add :name, :taken if siblings.any? { it != self && it.like?(self) } }, if: :name
  end

  def like?(other) = other.instance_of?(self.class) && Contact.fold(name) == Contact.fold(other.name)

  # What the owner has already stays as it is.
  def copy_to(owner, **)
    owner.public_send(self.class.table_name).create! attributes.except("id", "owner_type", "owner_id", "test_data", "created_at", "updated_at") unless owner.has?(self)
  end

  private

  def siblings = owner.public_send(self.class.table_name)
end
