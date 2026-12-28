# How far an activity is. A member moves it on with one click. Whether it has finished is asked of the
# clock and never stored.
module Activity::Phase
  extend ActiveSupport::Concern

  NEXT = {"tentative" => %w[save_the_date details], "save_the_date" => %w[details], "details" => %w[recap], "recap" => []}

  included do
    belongs_to :cancelled_by, class_name: "Member", optional: true

    enum :phase, NEXT.keys.index_by(&:itself), default: "tentative", validate: true
  end

  def next_phases
    return [] if cancelled? || !has_page?

    NEXT.fetch(phase).select { it != "recap" || finished? }
  end

  # Publishes the first text of the activity with it. A translation stays a draft until somebody has read
  # it. seen is the mark of the first text that the member had read: another one by now would go out unread.
  # False, with an error, when something is missing.
  def enter(phase, by:, seen: first_text_mark)
    transaction do
      lock!
      next true if self.phase == phase
      next refuse_phase(:not_next) unless phase.in?(next_phases)
      current_editions.reset
      next refuse_phase(:text_changed) unless first_text_mark == seen
      next refuse_phase(:no_price) if phase == "details" && kind.price_needed? && rates.none?
      next refuse_phase(:only_translation) if first_text&.draft? && first_text.translation?
      next refuse_phase(first_text&.errors&.of_kind?(:base, :people) ? :people : :text_unfinished) unless first_text&.publish(by:)

      current_editions.reset
      live_editions.reset
      update!(phase:, announced_at: announced_at || Time.current)
      prepare_social_post
      board_notices.create! kind: phase
      true
    end
  end

  def first_text_mark = first_text&.mark.to_s

  def finished? = dated? && ends_at <= Time.current
  def cancelled? = cancelled_at.present?

  def can_be_cancelled? = dated? && !cancelled? && !finished?

  def cancel(by:)
    transaction do
      next false unless mark_cancelled(by:)

      board_notices.create! kind: "activity_cancelled"
      board_notices.create! kind: "refund_list" if Activity::RefundList.new(self).any?
      true
    end
  end

  # False once the money of those who were coming goes back: they were told that there is no activity.
  def take_up_again
    with_lock { bookings.none?(&:refunded_for_cancelled?) && update!(cancelled_at: nil, cancelled_by: nil) }
  end

  private

  # The board is told by whoever calls it.
  def mark_cancelled(by:, at: Time.current)
    lock!
    can_be_cancelled? && update!(cancelled_at: at, cancelled_by: by)
  end

  def refuse_phase(reason)
    errors.add :phase, reason, message: self.class.refusal(reason)
    false
  end
end
