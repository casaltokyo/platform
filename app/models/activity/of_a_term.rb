# A session of the Patufets. The families that are signed in pick their saved children for it.
module Activity::OfATerm
  extend ActiveSupport::Concern

  # What a family sees of one of its children: the booking that has it already, or why it cannot be picked.
  Pick = Data.define(:child, :attendee, :reason)

  # The list of who comes, for the teacher.
  SHEET_TASK = "teacher_sheet"

  included do
    belongs_to :term, optional: true, inverse_of: :sessions

    has_many :sheet_links, -> { where(task: SHEET_TASK) }, class_name: "PersonalLink", as: :subject, dependent: :destroy

    normalizes :term_id, with: -> { it.presence }
    before_validation -> { self.term = nil }, unless: -> { kind.in_terms? }
    validates :term, presence: {message: refusal(:gone)}, if: -> { term_id && term_id_changed? }

    after_save -> { sheet_links.where(cancelled_at: nil).update_all expires_at: sheet_ends_at }, if: :saved_change_to_ends_at?

    scope :of_terms, -> { where.not(term_id: nil) }
    scope :for_programme, -> { order(:starts_at, :id).for_list.includes(:rates) }
  end

  def for_families? = term_id.present?

  def day = starts_at.to_date
  # The day after, a link shows nothing.
  def sheet_ends_at = ends_at.end_of_day

  # By the age of that day.
  def category_of(child) = Attendee.category_at(child.age(on: day))

  # The children that have a place or wait for one, or for whom somebody is finishing the form, by their identifier.
  # without is the booking that another one takes the place of.
  def attendees_of_children(ids, without: nil)
    ApplicationRecord.uncached do
      Attendee.where(child_id: ids, cancelled_at: nil).where.not(booking: without).joins(:booking).merge(bookings.where.not(state: Booking::OVER)).includes(booking: %i[hold payments])
        .reject { it.booking.left_behind? }.index_by(&:child_id)
    end
  end

  def picks(children, without: nil)
    coming = attendees_of_children(children.map(&:id), without:)
    children.map do |child|
      attendee = coming[child.id]
      Pick.new(child:, attendee:, reason: attendee ? :signed_up : why_not_for(child))
    end
  end

  private

  def why_not_for(child)
    return :no_birth_date unless child.birth_date

    :other_age unless category_of(child).in? bands_on_offer
  end
end
