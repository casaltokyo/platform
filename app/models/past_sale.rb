# Something that was sold in the site before this one and is no booking here: a pack of lessons, a donation, or the
# places of an activity that has no page. The money is in its payments.
class PastSale < ApplicationRecord
  include Importable
  include Sensitive
  include PaidBySomebody

  belongs_to :contact, optional: true

  enum :kind, %w[activity plan shop].index_by(&:itself), validate: true, prefix: true

  normalizes :title, with: -> { it.squish }
  validates :title, presence: true

  def self.forget_old = settled.where(sold_at: ..Retention::PARTICIPATION.ago).where.not(contact_id: nil).find_each.count { it.forget_person || true }

  # The person was deleted, or it is long ago. What was sold stays in the accounts, and its payments say who paid.
  def forget_person
    transaction do
      remember_payer
      update_columns contact_id: nil
    end
  end

  # Who bought it, as every payable says it.
  def label = contact&.label
  def name_for_board = title
end
