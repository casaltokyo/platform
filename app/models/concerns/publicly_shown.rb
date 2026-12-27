# A model that public pages show. A page carries the tag of each record that was loaded while it
# rendered, and a save or a deletion purges the pages with that tag.
#
#   class Post < ApplicationRecord
#     include PubliclyShown
#     shown_as "po"
#   end
#
# A page that shows several records, or the first of an order, reads them through listed:
# Post.listed.latest. The page then carries the tag of the list, also when the list is empty, and a
# new record purges it. update_all, insert_all, delete_all and touch purge nothing: follow them with
# EdgePurge.ask, or put them in EdgePurge.once_for_everything.
module PubliclyShown
  extend ActiveSupport::Concern

  included do
    class_attribute :edge_code

    scope :listed, -> {
      EdgeTags.show edge_tag("list")
      all
    }

    after_find -> { EdgeTags.show(*edge_tags) }, if: -> { EdgeTags.shown }
    # A piece can move to another owner, and the page of the first one shows it too.
    before_update -> { EdgePurge.ask self.class.unscoped.find(id).edge_tags }, if: -> { has_changes_to_save? && !edge_code }
    after_save :purge_from_edge, if: :saved_changes?
    after_destroy :purge_from_edge
  end

  class_methods do
    # Two letters that no other model has.
    def shown_as(code) = self.edge_code = code

    # For what the menu, the footer or every page depends on.
    def shown_on_every_page = shown_as(EdgeTags::SITE)

    def edge_tag(suffix)
      raise "#{name} is shown in public pages and does not say how: see PubliclyShown" unless edge_code
      (edge_code == EdgeTags::SITE) ? EdgeTags::SITE : "#{edge_code}-#{suffix}"
    end

    # The end of the identifier is its random part. Two records with the same one would only cause a
    # purge too many.
    def edge_tag_of(id) = edge_tag(id.last(12))
  end

  # A model shown only as a piece of another overrides this with the tags of that one,
  # and has no shown_as.
  def edge_tags = [self.class.edge_tag_of(id)]

  # The pages that show the record, and those with a list of its kind.
  def purge_tags = edge_tags | (edge_code ? [self.class.edge_tag("list")] : [])

  private

  def purge_from_edge = EdgePurge.ask(purge_tags)
end
