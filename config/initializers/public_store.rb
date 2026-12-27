# Every file of the public store has a row in PublicFile, written in the transaction that creates or
# deletes the file.
ActiveSupport.on_load :active_storage_blob do
  # Cloudflare looks at the ending of an address to decide whether it stores the file.
  before_create if: -> { service_name == PublicFile::STORE } do
    ending = filename.extension_with_delimiter.downcase
    self.key += ending if ending.match?(/\A\.[a-z0-9]{1,5}\z/) && !key.end_with?(ending)
  end
  # The file is written after this transaction, and then looked at. This is for when that never happens,
  # and late enough for the work that was cut to have begun again and replaced the file.
  after_create -> { PublicFile.look_at key, at: 1.hour.from_now }, if: -> { service_name == PublicFile::STORE }
  after_destroy -> { PublicFile.look_at key }, if: -> { service_name == PublicFile::STORE }
end

ActiveSupport.on_load :active_storage_attachment do
  # Rails deletes the file in a job, which can get lost.
  after_destroy -> { blob.destroy! }, if: -> { blob.service_name == PublicFile::STORE && ActiveStorage::Attachment.where(blob_id:).none? }
end
