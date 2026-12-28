# What another group asked us to spread, in an issue of the newsletter: of whom it is, its last day, its title, a few
# sentences and the link of the group, or else the community page.
class Block::AnnouncementCard < Block
  include Block::Card

  FIELDS = %i[announcement_id sentences]

  setting :announcement_id, :sentences

  def self.to_choose = Announcement.current

  def announcement = edition.announcements[announcement_id]
  def text_shown = announcement.live_edition(edition.language)

  def refusal
    announcement = self.announcement
    if Announcement.parts_off.any?
      :part_off
    elsif announcement.nil?
      :missing
    elsif !announcement.approved?
      :not_approved
    elsif announcement.ended?
      :ended
    end
  end
end
