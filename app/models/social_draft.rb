# The text of a post for one network in one language. Until somebody writes another, it is made from what the
# activity says each time that it is read, so a new date or price is in it by itself.
class SocialDraft < ApplicationRecord
  include HasProposals
  include HasSettings
  include HasTasks

  NETWORKS = Network::ALL
  LONGEST_TEXT = 10_000
  TAKEDOWN = "photo_takedown"

  has_settings :text

  belongs_to :social_post, inverse_of: :drafts
  belongs_to :posted_by, class_name: "Member", optional: true
  belongs_to :taken_down_by, class_name: "Member", optional: true
  # The one that it was posted with. It is kept to know where a photo is when it has to go.
  belongs_to :photo, optional: true
  belongs_to :photo_removal, optional: true

  normalizes :text, with: -> { it.gsub("\r\n", "\n").strip.presence }

  validates :network, inclusion: NETWORKS.keys
  validates :language, inclusion: Edition::LANGUAGES
  validates :text, length: {maximum: LONGEST_TEXT}
  validate -> { errors.add :text, :posted, message: I18n.t("gestio.social_drafts.refusals.posted", locale: :ca) }, on: :update, if: -> { posted_at_in_database && posted_at && text_changed? }

  before_validation -> { self.test_data = social_post.test_data }, on: :create

  scope :in_order, -> { in_order_of(:network, NETWORKS.keys).in_order_of(:language, Edition::LANGUAGES) }
  scope :posted, -> { where.not(posted_at: nil) }
  # Where a photo of the site is, as far as the board has said.
  scope :with_photo_out, -> { posted.where.not(photo_id: nil).where(taken_down_at: nil) }
  scope :to_take_down, -> { where.not(takedown_asked_at: nil).where(taken_down_at: nil) }

  delegate :activity, to: :social_post

  class << self
    # What to save of a form. mark is that of the text that the activity gave when the form was opened: one that
    # is still the same was not written by anybody.
    def typed(text, mark:)
      text = normalize_value_for(:text, text)
      (text.nil? || mark_of(text) == mark) ? {text: nil, written_from: nil} : {text:, written_from: mark}
    end

    def mark_of(text) = Digest::SHA256.hexdigest(text)
  end

  def network_of = NETWORKS.fetch(network)

  def words = text || from_activity
  def from_activity = @_from_activity ||= Wording.new(self).to_s
  def mark_of_activity = self.class.mark_of(from_activity)

  # The activity says something else than when somebody wrote this text.
  def outdated? = !posted? && text.present? && written_from != mark_of_activity

  # Whether visitors can read the activity in this language.
  def translated? = activity.live_edition(language).present?

  def posted? = posted_at.present?
  def to_take_down? = takedown_asked_at.present? && taken_down_at.nil?

  # text and photo_id are those on the page of whoever posted it. The activity can say something else by now, and
  # the photo can be gone.
  def mark_posted(photo_id:, by:, text: nil)
    transaction do
      lock!
      next true if posted?

      photo = Photo.find_by(id: photo_id)
      update!(text: text.presence || words, posted_at: Time.current, posted_by: by, photo:)
      ask_to_take_down if photo_id.present? && photo.nil?
      true
    end
  end

  # For a click by mistake. Not when its photo has to go: that ends only when somebody has taken it down.
  def unmark_posted
    with_lock do
      next false unless posted? && takedown_asked_at.nil?

      # A text that nobody wrote follows the activity again.
      update! posted_at: nil, posted_by: nil, photo: nil, text: (text if written_from)
    end
  end

  # Its photo is not on the site any more. It stays asked until somebody says that it is done, here or in the
  # tasks of the board.
  def ask_to_take_down
    return if takedown_asked_at

    update! takedown_asked_at: Time.current
    Task.ask I18n.t("gestio.social_drafts.takedown.task", locale: :ca, network: network_of.label, name: activity.name).truncate(PlanPiece::LONGEST_NAME), kind: TAKEDOWN, about: self
  end

  def take_down(by:) = with_lock { to_take_down? && tasks.undone.find_by!(kind: TAKEDOWN).finish(by:) }

  def task_done(task) = update!(taken_down_at: task.done_at, taken_down_by: task.done_by)
  def task_taken_back(_task) = update!(taken_down_at: nil, taken_down_by: nil)

  def given_for(_purpose) = Wording.new(self).facts

  def proposal = proposals.order(:id).last

  def ask_for_proposal(by:)
    transaction do
      lock!
      next if posted?

      give_up_earlier_proposals(by:)
      propose :social_text
    end
  end

  # working, failed, outdated or ready. Nil when there is nothing to decide.
  def proposal_stage
    latest = proposal
    return if latest.nil? || latest.decision
    return "working" if latest.pending? || latest.in_progress?
    return "failed" if latest.failed?

    latest.outdated? ? "outdated" : "ready"
  end

  def proposed_text(proposal = self.proposal) = [proposal.answer["text"].strip, Wording.new(self).address].join("\n\n")

  # seen is the settings_mark of the text that it takes the place of. False when somebody has changed that, has
  # decided, or has posted it, or when the activity says something else by now.
  def use(proposal, seen:, by:)
    transaction do
      lock!
      next false unless settings_mark == seen && !posted? && proposal.accept(by:)

      update! text: proposed_text(proposal), written_from: mark_of_activity
    end
  end
end
