# The places that nobody has paid when the date to pay has passed. The board gets paid, or releases them.
module Activity::UnpaidPlaces
  extend ActiveSupport::Concern

  UNPAID = "unpaid_places"

  class_methods do
    def ask_about_unpaid_places
      not_cancelled.where(id: Booking.unpaid.select(:activity_id)).find_each(&:ask_about_unpaid_places)
    end
  end

  def overdue_bookings
    cancelled? ? [] : bookings.unpaid.includes(:attendees, :products, payments: :refunds).select(&:overdue?)
  end

  # A member who says that it is done is asked again only for those who signed up later. What the application finished by
  # itself, because the date moved for example, does not count.
  def ask_about_unpaid_places
    with_lock do
      done_at = tasks.where(kind: UNPAID).where.not(done_by: nil).maximum(:done_at)
      next if overdue_bookings.none? { done_at.nil? || it.confirmed_at.after?(done_at) }

      Task.ask I18n.t("gestio.payments.task", locale: :ca, name:).truncate(PlanPiece::LONGEST_NAME), kind: UNPAID, about: self, responsible: current_responsible
    end
  end

  private

  def finish_unpaid_places
    asked = tasks.undone.where(kind: UNPAID).to_a
    asked.each { it.finish by: nil } if asked.any? && overdue_bookings.none?
  end
end
