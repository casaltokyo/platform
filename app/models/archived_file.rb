# An original of the old site, kept because that site will close. It is private, and stays when the photo
# that shares its file is deleted.
class ArchivedFile < ApplicationRecord
  has_one_attached :file

  validates :outside_id, :name, :byte_size, presence: true

  # The same file, uploaded there more than once.
  def copies = self.class.where.not(id:).joins(:file_blob).where(active_storage_blobs: {checksum: file.blob.checksum})

  def path = file.blob.service.path_for(file.key)
end
