# Something that was sold in the site before this one and is no booking here: a pack of lessons, a donation, or the
# places of an activity that has no page. The money is in its payments.
class PastSale < ApplicationRecord
  include Importable
  include Sensitive

  belongs_to :contact, optional: true
  has_many :payments, as: :payable, dependent: :restrict_with_exception

  enum :kind, %w[activity plan shop].index_by(&:itself), validate: true, prefix: true

  normalizes :title, with: -> { it.squish }
  validates :title, presence: true

  # Who bought it, as every payable says it.
  def label = contact&.label
  def name_for_board = title
end
