# An activity in an issue of the newsletter: when, where, its title, a few sentences and a link. All but the
# sentences come from the activity each time, so a change of its date is in the mail too.
#
# Not Block::Activity, which every other kind of block would find in the place of the model.
class Block::ActivityCard < Block
  FIELDS = %i[activity_id sentences]
  LONGEST = 600

  self.worded = %i[sentences]

  setting :activity_id, :sentences

  validates :sentences, length: {maximum: LONGEST}
  validate -> { errors.add :activity_id, refusal_in_words if refusal }, on: :publication, unless: :left_out?

  def self.to_choose = Activity.where(hidden_at: nil, announced_at: ..Time.current).not_cancelled.upcoming

  def checked? = true

  def activity = (Activity.find_by(id: activity_id) if activity_id)

  # Why it cannot be in the mail, or nil.
  def refusal
    activity = self.activity
    if activity.nil?
      :missing
    elsif !activity.visible?
      :not_announced
    elsif activity.cancelled?
      :cancelled
    elsif activity.finished?
      :finished
    elsif activity.live_edition(edition.language).nil?
      :no_text
    end
  end

  def refusal_in_words = refusal&.then { I18n.t(it, scope: "gestio.blocks.activity_card.refusals", locale: :ca) }

  def nothing_to_show? = refusal.present?

  # Without sentences of its own, those that its page begins with.
  def sentences_to_show = sentences || activity.live_edition(edition.language).first_sentences(3)
end
