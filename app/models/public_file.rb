# A file of the public store, by its key. Its work makes R2 and Cloudflare match what is here: a file
# that exists is copied, and one that was deleted goes everywhere.
class PublicFile < ApplicationRecord
  include Claimable

  STORE = "public"
  BROWSERS_KEEP_FOR = 1.day

  after_update_commit -> { carry_out_later }, if: -> { due_at <= Time.current }

  # Also takes the row from a worker that has it now, whose work may already be out of date.
  def self.look_at(key, at: Time.current)
    transaction { find_or_initialize_by(key:).update!(state: "pending", attempts: 0, claimed_at: nil, due_at: at) }
  end

  def self.store = ActiveStorage::Blob.services.fetch(STORE)

  # What a browser gets with the file.
  def self.headers_of(blob)
    metadata = blob.service_metadata
    disposition = metadata.key?(:disposition) ? ActionDispatch::Http::ContentDisposition.format(disposition: metadata[:disposition], filename: blob.filename.sanitized) : "inline"
    {"Cache-Control" => "public, max-age=#{BROWSERS_KEEP_FOR.to_i}", "Content-Disposition" => disposition, "Content-Type" => metadata[:content_type]}
  end

  # The row goes with the file. The other rows failed because a service did, and now it works.
  def finish!(**)
    transaction do
      super
      self.class.failed.update_all(state: "pending", attempts: 0, due_at: Time.current, updated_at: Time.current)
      destroy! unless blob
    end
  end

  private

  # Not from memory: another process may have deleted it since this one asked.
  def blob = ActiveStorage::Blob.uncached { ActiveStorage::Blob.find_by(key:) }

  def work
    copy
    # Asked after the copy: whoever deleted the file meanwhile may have been here before it arrived.
    remove unless blob
    purge_address
  end

  def copy
    blob&.then { |blob| File.open(self.class.store.path_for(key), "rb") { r2.store key, it, checksum: blob.checksum, headers: self.class.headers_of(blob) } }
  end

  def remove
    self.class.store.delete key
    r2.delete key
  end

  # After a copy too, because Cloudflare also stores that there was no such file.
  def purge_address
    return unless Object.const_defined?(:CloudflareGateway)

    CloudflareGateway.current(part: nil).change("purge_cache", {files: [self.class.store.url(key)]}, method: "POST")
  end

  def r2 = R2Gateway.current(part: nil)

  # What stops one file stops them all, so the board gets one incident.
  def incident_key = model_name.name
end
