# The photo that stands for a record in the lists and in what social networks show. Included after
# Addressed, whose records have none.
module HasPoster
  extend ActiveSupport::Concern

  included do
    belongs_to :poster, -> { listed.choosable }, class_name: "Photo", optional: true
  end

  def picture = poster

  def poster_id=(id)
    super(Photo.chosen(id.presence).first&.id)
  end
end
