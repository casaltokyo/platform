class Gestio::AnnouncementsController < Gestio::RecordsController
  private

  def model = Announcement
  def in_order = Announcement.for_members
  def fields = %i[ends_on link organization]
  def first_fields = params.expect(record: %i[organization])

  def show_list(**)
    @record ||= Announcement.new
    @records = one_page(for_list(in_order), total: Announcement.count)
    render("gestio/announcements/index", **)
  end
end
