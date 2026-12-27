# A file of the public store, by its key. Its work makes R2 and Cloudflare match what is here: a file
# that exists is copied, and one that was deleted goes everywhere.
class PublicFile < ApplicationRecord
  include Claimable

  STORE = "public"
  BROWSERS_KEEP_FOR = 1.day

  Damaged = Class.new(ApplicationGateway::Refused)

  after_update_commit -> { carry_out_later }, if: -> { due_at <= Time.current }

  # Also takes the row from a worker that has it now, whose work may already be out of date.
  def self.look_at(key, at: Time.current)
    transaction { find_or_initialize_by(key:).update!(state: "pending", attempts: 0, claimed_at: nil, removed_at: nil, due_at: at) }
  end

  def self.store = ActiveStorage::Blob.services.fetch(STORE)

  # What a browser gets with the file.
  def self.headers_of(blob)
    metadata = blob.service_metadata
    disposition = metadata.key?(:disposition) ? ActionDispatch::Http::ContentDisposition.format(disposition: metadata[:disposition], filename: blob.filename.sanitized) : "inline"
    {"Cache-Control" => "public, max-age=#{BROWSERS_KEEP_FOR.to_i}", "Content-Disposition" => disposition, "Content-Type" => metadata[:content_type]}
  end

  def finish!(**)
    transaction do
      super
      Incident.solve key: own_incident_key
      # They failed because R2 or Cloudflare did, and now the same request works.
      self.class.failed.where(failed_for: operation).start_again
      blob ? tell_owners : settle_removal
    end
  end

  def give_back(error)
    @reason = error.is_a?(Damaged) ? "damage" : operation
    transaction do
      super
      update_columns failed_for: @reason if failed?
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
    return unless (file = blob)

    path = self.class.store.path_for(key)
    raise Damaged.because(:damaged_file) unless File.exist?(path) && OpenSSL::Digest::MD5.file(path).base64digest == file.checksum
    File.open(path, "rb") { r2.store key, it, checksum: file.checksum, headers: self.class.headers_of(file) }
  end

  def remove
    self.class.store.delete key
    r2.delete key
  end

  # A copy that was on its way can still arrive after the removal, and its worker may have died. So the
  # row stays until a second removal, when no copy can be left.
  def settle_removal
    if removed_at
      # The incident of the others that wait must not go with this row.
      other = self.class.failed.where(failed_for: "copy").first
      incidents.unsolved.update_all record_id: other.id if other
      return destroy!
    end

    update! state: "pending", attempts: 0, claimed_at: nil, removed_at: Time.current, due_at: ABANDONED_AFTER.from_now
  end

  def tell_owners = blob.attachments.map(&:record).each { it.try(:public_file_arrived) }

  # After a copy too, because Cloudflare also stores that there was no such file.
  def purge_address
    return unless Object.const_defined?(:CloudflareGateway)

    CloudflareGateway.current(part: nil).change("purge_cache", {files: [self.class.store.url(key)]}, method: "POST")
  end

  def r2 = R2Gateway.current(part: nil)

  def operation = blob ? "copy" : "removal"

  # A service that fails stops them all, so the board gets one incident for the copies and one for the
  # removals: one can work while the other is refused. A damaged file has its own.
  def incident_key = (@reason == "damage") ? own_incident_key : "#{model_name.name}/#{operation}"

  def own_incident_key = "#{model_name.name}/#{id}"
end
