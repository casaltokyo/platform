module GestioHelper
  def subject_in_words(subject) = Subscription.name_of(subject, locale: :ca)

  def gestio_button_to(label, url, **) = button_to(label, url, class: "button-quiet", **)

  def workspace_menu = @_workspace_menu ||= WorkspaceMenu.groups

  def workspace_link(entry, **)
    link_to t(entry.name, scope: "gestio.menu"), public_send(entry.route), aria: {current: place_in(entry)}, **
  end

  def workspace_group_open?(group) = group.entries.any? { place_in it }

  private

  # The page of the entry, or one that is reached from it.
  def place_in(entry)
    path = public_send(entry.route)
    return "page" if request.path == path

    "true" if request.path.start_with?("#{path}/")
  end
end
