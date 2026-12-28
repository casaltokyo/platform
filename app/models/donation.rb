# Money that somebody gives to the Casal, paid online. Nobody owes them anything for it, so it has no state of its
# own: it was made when one of its payments has come.
class Donation < ApplicationRecord
  include Payable
  include Sensitive

  # What the form offers, in yen.
  AMOUNTS = [1000, 2500, 5000, 10_000, 25_000, 50_000]
  OTHER = "other"
  TIME_TO_PAY = 1.hour
  LONGEST_NAME = 100

  belongs_to :contact, optional: true
  # The running of the Casal in the grant year in which it was paid.
  belongs_to :activity, optional: true
  has_many :messages, class_name: "Donation::Message", dependent: :destroy, inverse_of: :donation

  # One of AMOUNTS or OTHER, and then what was typed.
  attribute :chosen, :string
  attribute :other_amount, :string

  encrypts :name

  normalizes :name, with: Contact::TIDY
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it) }
  # A yen has no decimals: a point or a comma stands before three digits, or the amount is refused. So are two amounts.
  normalizes :other_amount, with: -> { it.unicode_normalize(:nfkc).gsub(/\A[\s¥]+|[\s¥円]+\z|(?<=\d)[.,\s](?=\d{3}(?!\d))/, "") }

  before_validation -> { self.amount = (chosen == OTHER) ? other_amount : chosen }, on: :create, if: :chosen

  with_options on: :create do
    validates :name, length: {maximum: LONGEST_NAME}
    validates :email_address, format: URI::MailTo::EMAIL_REGEXP, length: {maximum: Identity::LONGEST_ADDRESS}
    validates :amount, numericality: {only_integer: true}
    validate :check_amount, if: -> { errors[:amount].empty? }
  end

  # Nobody pays for these any more. The contact stays, as the one of a booking that nobody finished does.
  def self.forget_old
    came_or_can_come = Payment.where(payable_type: name, status: [*Payment::UNDER_WAY, "succeeded"])
    where(created_at: ..30.days.ago).where.not(id: came_or_can_come.select(:payable_id)).find_each.count do |donation|
      donation.transaction do
        # One can have begun since the list was read.
        next if donation.payments.any? { it.under_way? || it.money_succeeded? }

        donation.payments.each(&:destroy!)
        donation.reload.destroy!
      end
    end
  end

  # known is the contact of whoever is signed in. False, and nothing is kept, when something is missing.
  def send_in(known:, questions:, answer:)
    return false if invalid?

    transaction do
      self.contact = known || Contact.of_visitor(email_address, name:, language:)
      self.test_data = contact.trying?
      next true if Consent.give(contact, questions, answer:, form: "donation", proven: known.present?) && save

      errors.add :base, :consent
      raise ActiveRecord::Rollback
    end || false
  end

  def label = name || email_address
  def name_for_board = I18n.t("gestio.donations.one", locale: :ca)

  def reasons_to_return = super - %w[faulty]

  def paid? = payments.any?(&:money_succeeded?)
  alias_method :paid_already?, :paid?

  def total = amount
  def late = (:paid_already if paid?)
  def online? = Payment.kinds_for(amount).any?
  def obstacle = (:too_many_cards if payments.any?(&:too_many_cards?))
  # The box of the form had all of them.
  def mail_question = nil
  def payment_ends_at = TIME_TO_PAY.from_now
  def link_over? = false

  def paid(payment)
    update! activity: GrantYear.standing_at(payment.received_at, "running") unless activity
    messages.create! kind: "thanks"
    payment.board_notices.create! kind: "donation"
  end

  # It holds nothing for anybody.
  def payment_cancelled(_payment) = true

  # The person was deleted. The money stays in the accounts, and says who gave it.
  def forget_person
    transaction do
      remember_payer
      update_columns contact_id: nil, name: nil, email_address: nil
      forget_words_of_payments
    end
  end

  private

  def check_amount
    if amount < Payment::LEAST_ONLINE then errors.add :amount, :too_little, least: Payment::LEAST_ONLINE
    elsif Payment.kinds_for(amount).none? then errors.add :amount, :too_much
    end
  end
end
