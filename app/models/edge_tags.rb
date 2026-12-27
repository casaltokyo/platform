# The tags of the public page that is being rendered. Every stored copy of a page carries them, and a
# purge of one of them removes the copy.
class EdgeTags < ActiveSupport::CurrentAttributes
  # Carried by every page.
  SITE = "site"

  # Nil while no public page renders.
  attribute :shown
  attribute :importing

  def start = self.shown = Set[SITE]
  def show(*tags) = shown&.merge(tags)
end
