# Work for one or two members. role is for somebody who is not a member, such as "Voluntaris".
module ForMembers
  extend ActiveSupport::Concern

  included do
    belongs_to :responsible, class_name: "Member", optional: true
    belongs_to :second_responsible, class_name: "Member", optional: true

    normalizes :name, :role, with: -> { it.squish.presence }
    normalizes :details, with: -> { it.strip.presence }
    normalizes :responsible_id, :second_responsible_id, with: -> { it.presence }

    validates :name, presence: true, length: {maximum: PlanPiece::LONGEST_NAME}
    validates :role, length: {maximum: 100}
    validates :details, length: {maximum: 2_000}
  end

  def people = [responsible, second_responsible].compact.uniq

  # Whoever has left the board does nothing any more.
  def nobody? = people.none?(&:current?) && role.nil?

  private

  # For a copy.
  def work = {name:, details:, role:, responsible: Member.if_current(responsible), second_responsible: Member.if_current(second_responsible)}
end
