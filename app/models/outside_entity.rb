# A group that is not the Casal and whose receipts can count for its grant. Somebody there sends them with a
# personal link. The Casal pays none of them.
class OutsideEntity < ApplicationRecord
  LINK_TASK = "outside_expenses"

  has_settings :name

  has_many :expenses, dependent: :restrict_with_error
  has_many :personal_links, as: :subject, dependent: :destroy

  normalizes :name, with: -> { it.squish.presence }
  validates :name, presence: true, length: {maximum: 100}

  scope :in_order, -> { order(:name, :id) }

  # Until the grant of this year has been justified, in the December after its end.
  def self.links_end_at = GrantYear.last_day_of(Date.current).end_of_year.end_of_day

  def usable_links = personal_links.usable.where(task: LINK_TASK).includes(:added_by).order(:id)
end
