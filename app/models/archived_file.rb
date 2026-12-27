# An original of the old site, which is not there any more when that closes. It is private, and stays
# when the photo that shares its file is deleted.
class ArchivedFile < ApplicationRecord
  has_one_attached :file

  validates :outside_id, :name, :byte_size, presence: true

  def path = file.blob.service.path_for(file.key)
end
