# Who comes to a session, for whoever teaches it: names, ages of that day, allergies and photos, and nothing else of a
# family. The link of a session that was called off names nobody.
class Open::SessionSheetsController < Open::BaseController
  opened_by_personal_link Activity::SHEET_TASK

  def show
    @personal_link.openings.create!
    @session = @personal_link.subject
    @list = GuestList.new(@session)
    return if @session.cancelled?

    adults, children = @list.people.partition { it.category == "adult" }
    @people = [children, adults].flat_map { |people| people.sort_by { Contact.fold(it.child&.name || it.name) } }
  end
end
