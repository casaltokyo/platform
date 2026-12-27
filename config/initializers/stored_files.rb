# Every file has a row in StoredFile, written in the transaction that creates or deletes the file.
ActiveSupport.on_load :active_storage_blob do
  # A public file saved from its address then has a name that a computer can open.
  before_create if: -> { service_name == StoredFile::PUBLIC } do
    ending = filename.extension_with_delimiter.downcase
    self.key += ending if ending.match?(/\A\.[a-z0-9]{1,5}\z/) && !key.end_with?(ending)
  end
  # The file is written after this transaction, and then looked at. This is for when that never happens,
  # and late enough for the work that was cut to have begun again and replaced the file.
  after_create -> { StoredFile.look_at key, store: service_name, at: 1.hour.from_now }
  after_destroy -> { StoredFile.look_at key, store: service_name }
  # The removals wait for one another, and for an R2 that hangs. Visitors must not see the file meanwhile.
  after_destroy -> { EdgePurge.ask [StoredFile.edge_tag_of(key)] }, if: -> { service_name == StoredFile::PUBLIC }
end

ActiveSupport.on_load :active_storage_attachment do
  # Rails deletes the file in a job, which can get lost.
  after_destroy -> { blob.destroy! }, if: -> { ActiveStorage::Attachment.where(blob_id:).none? }
end
