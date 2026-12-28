# What an activity needs besides its texts: its budget, what to buy and who supplies it. The manual of a
# yearly activity has the same, and each can take from the other what it has not.
#
# The model says in has?(piece) and pieces which other pieces it has: tasks of its own kind.
module Planned
  extend ActiveSupport::Concern

  included do
    with_options as: :owner, inverse_of: :owner, dependent: :destroy do
      has_many :budget_lines, -> { order(:id) }
      has_many :shopping_items, -> { order(:id) }
      has_many :suppliers, -> { order(:id) }
    end
  end

  def pieces = [*budget_lines, *shopping_items, *suppliers]

  def has?(piece) = public_send(piece.class.table_name).any? { it.like? piece }

  # What another one has and this one has not.
  def lacking(other) = other.pieces.reject { has? it }

  def take(pieces) = transaction { pieces.each { it.copy_to self } }
end
