class Public::AnnouncementsController < Public::BaseController
  def index
    @announcements = Announcement.listed.shown_in(I18n.locale).includes(live_editions: {blocks: :rich_text_body})
  end
end
