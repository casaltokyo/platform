module MenuHelper
  SOCIAL = {"Instagram" => "https://www.instagram.com/casaltokyo", "X" => "https://x.com/casaltokyo", "Facebook" => "https://www.facebook.com/casaltokyo"}

  def menu_link(entry, **)
    label = t(entry.name, scope: "public.menu")
    # An anchor without an address is a link that leads nowhere yet.
    return tag.a(label, **) unless entry.page?

    link_to label, address_in(I18n.locale, entry.path), aria: {current: ("page" if open_page?(entry))}, **
  end

  def open_page?(entry) = entry.path ? this_page_in(I18n.default_locale) == entry.path : entry.entries.any? { open_page? it }
end
