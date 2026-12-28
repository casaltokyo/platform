class Gestio::AnnouncementsController < Gestio::RecordsController
  private

  def model = Announcement
  def in_order = Announcement.for_members
  def fields = %i[ends_on link organization]
  def first_fields = params.expect(record: %i[organization])

  def list_view = "gestio/announcements/index"

  def show_list(**)
    @record ||= Announcement.new
    super
  end
end
