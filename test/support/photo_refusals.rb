# Who does not want to appear, and nobody else.
module PhotoRefusals
  private

  def everybody_allows_photos
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
  end

  def refuse(name = "Dolors Prova", **) = PhotoRefusal.create!(name:, source: "message", **)
end
