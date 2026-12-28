# A pack of lessons that is on sale, as visitors see it. A LessonPack is the one of a pupil, and copies what it needs
# from here: what somebody has bought does not change with the prices.
class PackOffer < ApplicationRecord
  include PubliclyShown

  shown_as "pk"
  has_settings :name_ca, :name_ja, :lesson_count, :weeks, :price, :on_sale

  normalizes :name_ca, :name_ja, with: -> { it.squish.presence }

  # A lesson each week, unless the board gives more time.
  before_validation -> { self.weeks ||= lesson_count }

  validates :name_ca, :name_ja, presence: true, length: {maximum: 100}
  validates :lesson_count, numericality: {only_integer: true, in: 1..100}
  validates :weeks, numericality: {only_integer: true, in: 1..104}
  validates :price, numericality: {only_integer: true, in: Payment::KINDS["card"][:amounts]}
  validate -> { errors.add :base, :long_contract, message: LongContract.refusal }, if: -> { on_sale && errors.none? && LongContract.of_weeks?(weeks, price:) }

  scope :on_sale, -> { where(on_sale: true) }
  scope :in_order, -> { order(:name_ca, :lesson_count, :id) }

  def name(locale = I18n.locale) = {ca: name_ca, ja: name_ja}.fetch(locale.to_sym)
  def expires_on(from: Date.current) = from + weeks.weeks
end
