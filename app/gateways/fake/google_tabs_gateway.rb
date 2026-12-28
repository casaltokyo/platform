# Any file is this invented one, or what a test puts in files by its identifier.
class Fake::GoogleTabsGateway < GoogleTabsGateway
  include Fake::Recorder

  INVENTED = {name: "Castanyada de prova", tabs: {
    "0" => ["Tasques i pressupost", "Dos mesos abans | Reservar el parc | 8.000 ¥\nUna setmana abans | Comprar castanyes | 6 kg per a 40 persones"],
    "1" => ["Inscripcions", "Persona Inventada | 2 adults"]
  }}

  class_attribute :files, default: {}

  def self.reset
    super
    self.files = {}
  end

  def account = "plataforma@example.com"

  def list(kind, id)
    record(:list, kind:, id:)
    file = file_of(id)
    Listing.new(name: file[:name], tabs: file[:tabs].map { |tab, (title, _)| Tab.new(id: tab, title:, hidden: false) })
  end

  def read(kind, id, tabs)
    record(:read, kind:, id:, tabs:)
    file_of(id)[:tabs].slice(*tabs).transform_values(&:last)
  end

  private

  def file_of(id) = files.fetch(id, INVENTED)
end
