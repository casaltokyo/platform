# A file of either store, by its key. Its work makes the second copy in R2 match what is on the disk:
# a file that exists is copied, and one that was deleted goes everywhere, also from Cloudflare.
class StoredFile < ApplicationRecord
  include Claimable

  # The store that visitors may read. Every other one is private.
  PUBLIC = "public"

  Damaged = Class.new(ApplicationGateway::Refused)

  after_update_commit -> { carry_out_later }, if: -> { due_at <= Time.current }

  class << self
    # Also takes the row from a worker that has it now, whose work may already be out of date.
    def look_at(key, store:, at: Time.current)
      transaction do
        find_or_initialize_by(key:).tap { it.update!(store:, state: "pending", attempts: 0, claimed_at: nil, removed_at: nil, due_at: at) }.hand_over_incident
      end
    end

    def address_of(key) = ActiveStorage::Blob.services.fetch(PUBLIC).url(key)

    # The key is random, so its beginning is enough.
    def edge_tag_of(key) = "#{EdgeTags::ONE_FILE}#{key.first(12)}"

    def on_disk?(blob)
      path = blob.service.path_for(blob.key)
      File.exist?(path) && intact?(path, blob)
    end

    # For a server that lost its disk, once the database is back. Gives how many files came from R2, and
    # those that R2 does not have whole either.
    def bring_back
      back, lost = 0, []
      ActiveStorage::Blob.find_each do |blob|
        unless on_disk?(blob)
          next lost << blob unless fetch(blob)
          back += 1
        end
        # It may have been looked at while it was missing, also before a restore that stopped halfway.
        failed.where(key: blob.key).start_again
      end
      [back, lost]
    end

    # As with one_at_a_time, for the copies and for the removals.
    def carry_out_unfinished
      there = ActiveStorage::Blob.select(:key)
      [where(key: there), where.not(key: there)].each do |rows|
        rows.unfinished.find_each(&:carry_out_later) if rows.in_progress.where(claimed_at: Claimable::ABANDONED_AFTER.ago..).none?
      end
    end

    private

    def intact?(path, blob) = OpenSSL::Digest::MD5.file(path).base64digest == blob.checksum

    def fetch(blob)
      path = blob.service.path_for(blob.key)
      arriving = "#{path}.arriving"
      FileUtils.mkdir_p File.dirname(path)
      File.open(arriving, "wb") { |file| R2Gateway.current(part: nil).fetch blob.key, file }
      return false unless intact?(arriving, blob)

      # Cloudflare can have the damaged one.
      EdgePurge.ask [edge_tag_of(blob.key)] if File.exist?(path) && blob.service_name == PUBLIC
      File.rename arriving, path
      true
    rescue R2Gateway::NotThere
      false
    ensure
      FileUtils.rm_f arriving
    end
  end

  def carry_out_later = StoredFileJob.perform_later(self)

  def operation = blob ? "copy" : "removal"

  def finish!(**)
    transaction do
      super
      Incident.solve key: own_incident_key
      # They failed because R2 did, and now the same request works.
      self.class.failed.where(failed_for: operation).start_again
      settle_removal unless blob
    end
  end

  # The incident of the copies names one row for all that failed. When this one is no longer among them,
  # the board needs another to try again, or no incident.
  def hand_over_incident
    incident = incidents.unsolved.find_by(key: "#{model_name.name}/copy") or return
    other = self.class.failed.where(failed_for: "copy").first
    other ? incident.update!(record: other, retried_at: nil) : incident.close
  end

  def give_back(error)
    @reason = error.is_a?(Damaged) ? "damage" : operation
    transaction do
      super
      update_columns failed_for: @reason if failed?
      hand_over_incident if failed? && @reason == "damage"
    end
  end

  private

  # Not from memory: another process may have deleted it since this one asked.
  def blob = ActiveStorage::Blob.uncached { ActiveStorage::Blob.find_by(key:) }

  def work
    copy
    # Asked after the copy: whoever deleted the file meanwhile may have been here before it arrived.
    remove unless blob
  end

  def copy
    return unless (file = blob)

    raise Damaged.because(:damaged_file) unless self.class.on_disk?(file)
    File.open(file.service.path_for(key), "rb") { r2.store key, it, checksum: file.checksum }
  end

  # R2 comes last: while it does not answer, the file is already gone for visitors.
  def remove
    ActiveStorage::Blob.services.fetch(store).delete key
    EdgePurge.ask [self.class.edge_tag_of(key)] if store == PUBLIC
    r2.delete key
  end

  # A copy that was on its way can still arrive after the removal, and its worker may have died. So the
  # row stays until a second removal, when no copy can be left.
  def settle_removal
    return destroy! if removed_at

    update! state: "pending", attempts: 0, claimed_at: nil, removed_at: Time.current, due_at: ABANDONED_AFTER.from_now
  end

  def r2 = R2Gateway.current(part: nil)

  # A service that fails stops them all, so the board gets one incident for the copies and one for the
  # removals: one can work while the other is refused. A damaged file has its own.
  def incident_key = (@reason == "damage") ? own_incident_key : "#{model_name.name}/#{operation}"

  def own_incident_key = "#{model_name.name}/#{id}"
end
