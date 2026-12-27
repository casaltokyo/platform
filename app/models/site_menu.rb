# What the header and the footer link to, in order. The names are under public.menu.
module SiteMenu
  # path is the Catalan address. Nil for an entry that only opens its own list.
  Entry = Data.define(:name, :path, :entries) do
    def initialize(name:, path: nil, entries: []) = super

    # A page that does not exist yet has its place in the menu and no link.
    def page?
      Rails.application.routes.recognize_path(path).present?
    rescue ActionController::RoutingError
      false
    end
  end

  HOME = Entry.new(name: :home, path: "/")

  MAIN = [
    HOME,
    Entry.new(name: :classes, path: "/classes-de-catala"),
    Entry.new(name: :patufets, entries: [
      Entry.new(name: :patufets_about, path: "/patufets"),
      Entry.new(name: :patufets_programme, path: "/patufets/programacio"),
      Entry.new(name: :patufets_archive, path: "/patufets/arxiu"),
      Entry.new(name: :patufets_booking, path: "/patufets/reserva")
    ]),
    Entry.new(name: :contact, path: "/contacte"),
    Entry.new(name: :donations, path: "/donatius"),
    Entry.new(name: :activities, path: "/activitats"),
    Entry.new(name: :news, path: "/blog")
  ]

  ABOUT = Entry.new(name: :about, path: "/qui-som")

  LEGAL = [
    Entry.new(name: :privacy, path: "/privacitat"),
    Entry.new(name: :seller, path: "/avis-legal"),
    Entry.new(name: :refunds, path: "/devolucions"),
    Entry.new(name: :photos, path: "/fotos-de-les-activitats")
  ]
end
