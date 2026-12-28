# The words of a mail that is written every year, to copy.
class MailText < ApplicationRecord
  include CountedDays

  has_settings :name, :days_before, :body_ca, :body_ja

  belongs_to :manual

  normalizes :name, with: -> { it.squish.presence }
  normalizes :body_ca, :body_ja, with: -> { it.strip.presence }

  before_validation -> { self.test_data = manual.test_data }, on: :create

  validates :name, presence: true, length: {maximum: PlanPiece::LONGEST_NAME}
  validates :body_ca, :body_ja, length: {maximum: 10_000}

  scope :in_order, -> { order(arel_table[:days_before].desc.nulls_last, :id) }

  def bodies = {"ca" => body_ca, "ja" => body_ja}.compact
end
