# An activity in an issue of the newsletter: when, where, its title, a few sentences and a link. All but the
# sentences come from the activity each time, so a change of its date is in the mail too.
#
# Not Block::Activity, which every other kind of block would find in the place of the model.
class Block::ActivityCard < Block
  FIELDS = %i[activity_id sentences]
  LONGEST = 600

  self.worded = %i[sentences]

  setting :activity_id, :sentences

  # Not in a draft: the assistant may write more, and a member shortens it there.
  validates :sentences, length: {maximum: LONGEST}, on: :publication, unless: :left_out?
  validate -> { errors.add :activity_id, refusal_in_words if refusal }, on: :publication, unless: :left_out?

  def self.to_choose = Activity.announced.not_cancelled.upcoming

  def checked? = true

  def activity = edition.activities[activity_id]
  def activity_text = activity.live_edition(edition.language)

  def refusal
    activity = self.activity
    if !Part.on?(:activities)
      :part_off
    elsif activity.nil?
      :missing
    elsif !activity.visible?
      :not_announced
    elsif activity.cancelled?
      :cancelled
    elsif activity.finished?
      :finished
    elsif activity_text.nil?
      :no_text
    end
  end

  def refusal_in_words = refusal&.then { I18n.t(it, scope: "gestio.blocks.activity_card.refusals", locale: :ca) }

  def nothing_to_show? = refusal.present?
  def photographed = [activity&.poster].compact

  def sentences_to_show = sentences || activity_text.first_sentences(3)
end
