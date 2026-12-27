# The tags of the public page or file that is being answered. Every stored copy carries them, and a purge
# of one of them removes the copy.
class EdgeTags < ActiveSupport::CurrentAttributes
  # Carried by every page.
  SITE = "site"
  # Carried by every file, instead of the one of the pages: a deploy or a change in the menu purges all
  # the pages, and the server would otherwise have to send every photo again.
  ONE_FILE = "fi-"
  FILES = "#{ONE_FILE}all"

  # The tag whose purge does the work of this one.
  def self.all_like(tag) = tag.start_with?(ONE_FILE) ? FILES : SITE

  # Nil while nothing public is answered.
  attribute :shown
  attribute :importing

  def start(tag = SITE) = self.shown = Set[tag]
  def show(*tags) = shown&.merge(tags)
end
