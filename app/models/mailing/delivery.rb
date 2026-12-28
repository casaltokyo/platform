# One mail for one person, and what happened with it. The model belongs to a batch and defines recipient, who has
# the email_address, wanted?, written, which makes the mail, and the scope with_recipients.
module Mailing::Delivery
  extend ActiveSupport::Concern

  included do
    # Skipped are those whose mail was no longer wanted when it would leave: see wanted?.
    enum :state, %w[waiting sent refused skipped].index_by(&:itself), default: "waiting"

    # Nobody knows whether these arrived, and they are not sent again.
    scope :unclear, -> { waiting.where(batch: batches.failed.where.not(left_at: nil)) }
    # These wait for the board to try again.
    scope :stopped, -> { waiting.where(batch: batches.failed.where(left_at: nil)) }
  end

  class_methods do
    # That it was sent stays, and nothing says to whom.
    def forget_old = where(created_at: ..Retention::PARTICIPATION.ago).where.not(contact_id: nil).update_all(contact_id: nil, updated_at: Time.current)

    def batches = reflect_on_association(:batch).klass
  end

  def mail
    written.message.tap do
      it.message_stream = batch.stream
      it.metadata = {"batch" => batch_id, "delivery" => id}
    end
  end
end
