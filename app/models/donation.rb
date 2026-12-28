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
  has_many :messages, class_name: "Donation::Message", dependent: :destroy, inverse_of: :donation

  # One of AMOUNTS or OTHER, and then what was typed.
  attribute :chosen, :string
  attribute :other_amount, :string

  encrypts :name

  normalizes :name, with: Contact::TIDY
  normalizes :email_address, with: -> { Identity.normalize_value_for(:email_address, it) }
  # A yen has no decimals: a point or a comma stands before three digits, or the amount is refused.
  normalizes :other_amount, with: -> { it.unicode_normalize(:nfkc).gsub(/[\s¥円]|(?<=\d)[.,](?=\d{3}(?!\d))/, "") }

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
    where(created_at: ..30.days.ago).where.not(id: came_or_can_come.select(:payable_id)).find_each do |donation|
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
      self.contact = known || Contact.for(email_address, name:, language:)
      self.test_data = contact.test_data
      next true if Consent.give(contact, questions, answer:, form: "donation", proven: known.present?) && save

      errors.add :base, :consent
      raise ActiveRecord::Rollback
    end || false
  end

  def label = name || email_address
  def paid_for_in_words = I18n.t("gestio.donations.one", locale: :ca)

  def reasons_to_return = super - %w[faulty]

  def paid? = payments.any?(&:money_succeeded?)
  def ready_to_pay? = !paid? && payments.none?(&:too_many_cards?) && Payment.kinds_for(amount).any?

  # Before Stripe is asked, as for a booking. False when it cannot be paid now.
  def begin_payment(way)
    with_lock do
      errors.clear
      paid? ? refuse(:paid_already) : payment_by(way, amount:, due_at: TIME_TO_PAY.from_now)
    end
  end

  def paid(payment)
    messages.create! kind: "thanks"
    payment.board_notices.create! kind: "donation"
  end

  # It holds nothing for anybody.
  def payment_cancelled(_payment) = true

  def refunded(refund) = messages.create!(kind: "refunded", refund:)
  def refund_by_hand(refund) = messages.create!(kind: "refund_by_hand", refund:)

  # The money stays in the accounts, without the person.
  def forget_person
    update_columns contact_id: nil, name: nil, email_address: nil
    Refund.where(payment: payments).update_all note: nil
  end

  private

  def check_amount
    if amount < Payment::LEAST_ONLINE then errors.add :amount, :too_little, least: Payment::LEAST_ONLINE
    elsif Payment.kinds_for(amount).none? then errors.add :amount, :too_much
    end
  end
end
