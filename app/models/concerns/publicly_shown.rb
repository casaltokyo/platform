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
# new record purges it. update_all, insert_all and delete_all purge nothing: follow them with
# EdgePurge.ask, or put them in EdgePurge.once_for_everything.
module PubliclyShown
  extend ActiveSupport::Concern

  included do
    class_attribute :edge_code

    scope :listed, -> {
      EdgeTags.show edge_list_tag
      all
    }

    after_find { EdgeTags.show(*edge_tags) }
    after_save :purge_from_edge, if: :saved_changes?
    after_destroy :purge_from_edge
  end

  class_methods do
    # Two letters that no other model has.
    def shown_as(code) = self.edge_code = code

    # For what the menu, the footer or every page depends on.
    def shown_on_every_page = shown_as(nil)

    def edge_list_tag = edge_code ? "#{edge_code}-list" : EdgeTags::SITE
  end

  # The end of the identifier is its random part. Two records with the same one would only cause a
  # purge too many. A model shown only as a piece of another returns the tags of that one.
  def edge_tags = [edge_code ? "#{edge_code}-#{id.last(12)}" : EdgeTags::SITE]

  private

  def purge_from_edge = EdgePurge.ask(edge_tags | [self.class.edge_list_tag])
end
