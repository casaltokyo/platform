# An activity in an issue of the newsletter: when, where, its title, a few sentences and a link. A change of its
# date is in the mail too.
#
# Not Block::Activity, which every other kind of block would find in the place of the model.
class Block::ActivityCard < Block
  include Block::Card

  FIELDS = %i[activity_id sentences]

  setting :activity_id, :sentences

  def self.to_choose = Activity.announced.not_cancelled.upcoming

  def activity = edition.activities[activity_id]
  def activity_text = activity.live_edition(edition.language)
  alias_method :text_shown, :activity_text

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

  def photographed = [activity&.poster].compact
end
