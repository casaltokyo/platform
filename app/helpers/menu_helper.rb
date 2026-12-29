module MenuHelper
  def menu(area)
    @_menu ||= MenuEntry.at_the_top.shown.in_order.includes(:shown_entries).group_by(&:area)
    @_menu.fetch(area.to_s, [])
  end

  def menu_link(entry, **, &content)
    name = content ? capture(&content) : entry.name
    # An anchor without an address is a link that leads nowhere yet.
    return tag.a(name, **) unless entry.leads_somewhere?
    return link_to(name, entry.link, **) unless entry.of_site?

    link_to name, address_in(I18n.locale, entry.link), aria: {current: ("page" if open_page_at?(entry.link))}, **
  end

  # For a list that a mouse opens without a click, and the keyboard and a finger with its button.
  def opens_by_pointing
    {controller: "disclosure", action: "pointerenter->disclosure#enter pointerleave->disclosure#leave keydown.esc@window->disclosure#dismiss focusout->disclosure#closeUnfocused pointerdown@window->disclosure#closeOutside turbo:before-cache@document->disclosure#close"}
  end

  def open_below?(entry) = entry.list.any? { it.link && open_page_at?(it.link) }
end
