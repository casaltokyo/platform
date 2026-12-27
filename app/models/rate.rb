# What one person of an age pays, or a product that is sold with the activity, such as a kit. In yen.
class Rate < ApplicationRecord
  include PubliclyShown

  AGE_BANDS = %w[adult minor infant]

  belongs_to :activity, inverse_of: :rates

  enum :category, [*AGE_BANDS, "product"].index_by(&:itself), validate: true

  normalizes :name_ca, :name_ja, with: -> { it.squish.presence }

  validates :category, uniqueness: {scope: :activity_id}, unless: :product?
  validates :price, numericality: {only_integer: true, greater_than_or_equal_to: 0}
  validates :name_ca, :name_ja, presence: true, length: {maximum: 100}, if: :product?
  validates :stock, numericality: {only_integer: true, greater_than_or_equal_to: 0}, allow_nil: true

  # From the oldest to the youngest, and then the products as they were added.
  scope :in_order, -> { in_order_of(:category, categories.keys).order(:id) }

  def edge_tags = activity.edge_tags

  def name(locale = I18n.locale) = {ca: name_ca, ja: name_ja}.fetch(locale.to_sym)

  # Whether both are the price of the same thing.
  def stands_for?(other) = [category, name_ca, name_ja] == [other.category, other.name_ca, other.name_ja]

  def copy_to(activity, **) = dup.update!(activity:)
end
