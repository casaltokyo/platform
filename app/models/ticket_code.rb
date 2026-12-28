# A word that makes a ticket of one activity cheaper or free, for somebody who helps, for example. It counts for one
# ticket of a booking, the one for which it saves most, and price is what that ticket costs with it.
#
# Its uses are counted from the bookings, like the places: whoever waits in the list has one kept, and a booking that
# ends gives it back.
class TicketCode < ApplicationRecord
  # Only members read these.
  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.ticket_codes.refusals", locale: :ca) }

  # Without the letters and digits that look alike.
  LETTERS = [*"A".."Z", *"2".."9"] - %w[I L O]
  LENGTH = 5..20
  MOST_USES = 500

  belongs_to :activity, inverse_of: :ticket_codes
  belongs_to :added_by, class_name: "Member"
  has_many :attendees, dependent: :restrict_with_exception

  normalizes :code, with: -> { it.unicode_normalize(:nfkc).gsub(/[[:space:]]/, "").upcase.presence }
  normalizes :note, with: -> { it.squish.presence }

  before_validation -> { self.code ||= Array.new(8) { LETTERS.sample(random: SecureRandom) }.join }, on: :create
  before_validation -> { self.test_data = activity.test_data }, on: :create

  validates :code, length: {in: LENGTH}, format: {with: /\A[\p{L}\p{N}-]+\z/, message: refusal(:letters)}, uniqueness: {scope: :activity_id}
  validates :note, length: {maximum: 100}
  validates :price, numericality: {only_integer: true, greater_than_or_equal_to: 0}
  validates :uses, numericality: {only_integer: true, greater_than: 0, less_than_or_equal_to: MOST_USES}
  validate -> { errors.add :price, :saves_nothing, message: self.class.refusal(:saves_nothing) if price && activity.rates.reject(&:product?).none? { it.price > price } }, on: :create

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :usable, -> { where(withdrawn_at: nil) }

  # How many uses of each one, for a list.
  def self.uses_of(codes) = Attendee.using_a_code.where(ticket_code: codes).group(:ticket_code_id).count.tap { it.default = 0 }

  # A note says who it was for. The code stays, because the tickets that used it do.
  def self.forget_old = where.not(note: nil).joins(:activity).merge(Activity.where(ends_at: ..Retention::PARTICIPATION.ago)).update_all(note: nil)

  def withdrawn? = withdrawn_at.present?

  # Whoever has used it already keeps what it saves.
  def withdraw = withdrawn? || update!(withdrawn_at: Time.current)

  def used(without: nil) = self.class.uncached { attendees.using_a_code.where.not(booking: without).count }
  def left(without: nil) = [uses - used(without:), 0].max

  def price_instead_of(full_price) = [price, full_price].min
  def saves(full_price) = full_price - price_instead_of(full_price)
end
