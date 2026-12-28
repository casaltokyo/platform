# Something to buy. With people, the quantity was enough for that many, and grows with those who come.
class ShoppingItem < ApplicationRecord
  include PlanPiece

  has_settings :name, :quantity, :unit, :people, :note

  normalizes :unit, with: -> { it.squish.presence }

  validates :quantity, numericality: {greater_than: 0, less_than: 1_000_000}, allow_nil: true
  validates :quantity, presence: true, if: :people
  validates :people, numericality: {only_integer: true, greater_than: 0}, allow_nil: true
  validates :unit, length: {maximum: 30}

  # Upwards, with as many decimals as it was written with. Nil when it does not depend on how many come.
  def quantity_for(number)
    return unless quantity && people && number

    (quantity * number / people).ceil((0..2).find { quantity.round(it) == quantity })
  end
end
