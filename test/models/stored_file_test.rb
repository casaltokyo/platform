require "test_helper"
require "support/sample_photos"

class StoredFileTest < ActiveSupport::TestCase
  include SamplePhotos

  class Sample < ApplicationRecord
    self.table_name = "stored_file_test_samples"

    has_one_attached :letter
    has_one_attached :poster, service: :public
  end

  setup do
    ActiveRecord::Base.connection.create_table(:stored_file_test_samples, id: :string) { it.timestamps }
    Sample.reset_column_information
  end

  test "a file of either store reaches R2, and one that names no store is private" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") }

    assert_equal [sample.poster.key, sample.letter.key].sort, r2.keys.sort
    assert_equal ["%PDF-1.4"], r2.values.uniq
    assert_equal ["public", "test"], [sample.poster.blob.service_name, sample.letter.blob.service_name]
    assert_equal [true, false], [sample.poster, sample.letter].map { it.service.public? }
    assert_equal [%w[done public], %w[done test]], StoredFile.order(:store).pluck(:state, :store)
    assert_equal "/fitxers-publics/#{sample.poster.key}", sample.poster.url
    assert sample.poster.key.end_with?(".pdf")
  end

  test "a deleted file of either store leaves the disk, R2 and the table" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") }
    paths = paths_of(sample)
    assert_equal [true, true], paths.map { File.exist? it }

    perform_enqueued_jobs { Sample.find(sample.id).destroy! }

    assert_equal [false, false], paths.map { File.exist? it }
    assert_empty r2
    assert_equal 2, StoredFile.count
    carry_out_second_removal
    assert_empty StoredFile.all
  end

  test "a file deleted while R2 is down is gone for visitors at once, and leaves R2 when it is back" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") }
    paths, tag = paths_of(sample), StoredFile.edge_tag_of(sample.poster.key)
    Fake::R2Gateway.fail_with ApplicationGateway::Unavailable.new("503")
    perform_enqueued_jobs { sample.destroy! }

    assert_equal [false, false], paths.map { File.exist? it }
    assert_equal [tag], EdgePurge.change.pluck(:tag)
    assert_equal 2, r2.size

    Fake::R2Gateway.fail_with nil
    travel 2.minutes
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_empty r2
    assert_empty Incident.all
  end

  test "without the key of R2 files are saved and shown, and the board has one incident" do
    samples = on_the_server(cloudflare_api_token: "token") do
      perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") } }
    end

    assert_equal [true], samples.flat_map { paths_of it }.map { File.exist? it }.uniq
    assert_match(/r2_bucket/, Incident.unsolved.sole.reason)
    assert Part[:public_site].tap { it.switch_off }.then { |part| on_the_server(cloudflare_api_token: "a", cloudflare_zone_id: "b", postmark_api_token: "c", turnstile_secret_key: "d", turnstile_site_key: "e") { part.switch_on } }

    perform_enqueued_jobs { Incident.unsolved.sole.try_again }
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_equal 4, r2.size
    assert_empty Incident.unsolved
  end

  test "what is missing or damaged on the disk comes back from R2, and nothing else is touched" do
    kept, missing, damaged, lost = perform_enqueued_jobs { Array.new(4) { |number| Sample.create! letter: attachable("letter.pdf", "%PDF-#{number}"), poster: attachable("poster.pdf", "%PDF-#{number}") } }
    paths_of(missing).each { FileUtils.rm_r File.dirname(it) }
    paths_of(damaged).each { File.write it, "%PDF" }
    paths_of(lost).each { File.delete it }
    Fake::R2Gateway.files = r2.except(lost.letter.key).merge(lost.poster.key => "cut")
    before = paths_of(kept).map { File.mtime it }
    EdgePurge.delete_all

    back, not_there = StoredFile.bring_back

    assert_equal [4, [lost.letter.key, lost.poster.key].sort], [back, not_there.map(&:key).sort & [lost.letter.key, lost.poster.key]]
    assert_equal ["%PDF-1"] * 2 + ["%PDF-2"] * 2, [missing, damaged].flat_map { paths_of it }.map { File.read it }
    assert_equal before, paths_of(kept).map { File.mtime it }
    assert_equal [StoredFile.edge_tag_of(damaged.poster.key)], EdgePurge.pluck(:tag)
    assert_equal [false, false], paths_of(lost).map { File.exist?(it) || File.exist?("#{it}.arriving") }
  end

  test "a restore that stopped halfway is run again, and no incident stays" do
    samples = perform_enqueued_jobs { Array.new(2) { Sample.create! letter: attachable("letter.pdf") } }
    samples.each { |sample| File.delete paths_of(sample).sole }
    perform_enqueued_jobs { samples.each { StoredFile.look_at it.letter.key, store: "test" } }
    assert_equal 2, Incident.unsolved.count

    fetched = 0
    real = Fake::R2Gateway.instance_method(:fetch)
    Fake::R2Gateway.define_method(:fetch) { |*arguments| ((fetched += 1) == 2) ? raise(ApplicationGateway::Unavailable, "cut") : real.bind_call(self, *arguments) }
    assert_raises(ApplicationGateway::Unavailable) { StoredFile.bring_back }
    # As when it was killed before the row of the first file was started again.
    StoredFile.where(state: "pending").update_all state: "failed"
    assert_equal [1, []], StoredFile.bring_back

    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_empty Incident.unsolved
  ensure
    Fake::R2Gateway.define_method :fetch, real
  end

  test "a deleted file leaves Cloudflare without waiting for its removal" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") }
    tag = StoredFile.edge_tag_of(sample.poster.key)
    EdgePurge.delete_all
    sample.poster.blob.then { |blob| sample.poster.delete && blob.destroy! }
    sample.letter.blob.then { |blob| sample.letter.delete && blob.destroy! }

    assert_equal [tag], EdgePurge.pluck(:tag)
  end

  test "one copy at a time, and a removal does not wait for the copies" do
    samples = Array.new(3) { Sample.create! letter: attachable("letter.pdf") }
    copied, other, removed = samples.map { StoredFile.find_by! key: it.letter.key }
    samples.last.destroy!
    jobs = [copied, other, removed].map { StoredFileJob.new it }

    assert_equal 1, StoredFileJob.concurrency_limit
    assert_equal jobs[0].concurrency_key, jobs[1].concurrency_key
    assert_not_equal jobs[0].concurrency_key, jobs[2].concurrency_key

    copied.claim
    assert_enqueued_with(job: StoredFileJob, args: [removed]) do
      assert_enqueued_jobs(1, only: StoredFileJob) { StoredFile.carry_out_unfinished }
    end

    # The worker of the copy died.
    travel Claimable::ABANDONED_AFTER + 1.second
    assert_enqueued_jobs(3, only: StoredFileJob) { StoredFile.carry_out_unfinished }
  end

  test "a file that was missed before it came back is copied again, and its incident ends" do
    sample = perform_enqueued_jobs { Sample.create! letter: attachable("letter.pdf") }
    File.delete paths_of(sample).sole
    perform_enqueued_jobs { StoredFile.look_at sample.letter.key, store: "test" }
    assert_equal 1, Incident.unsolved.count

    StoredFile.bring_back
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }

    assert_empty Incident.unsolved
  end

  test "a copy that arrives after the deletion, and whose worker died, is removed too" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    key = sample.poster.key
    perform_enqueued_jobs { sample.destroy! }
    assert_empty r2

    Fake::R2Gateway.files = {key => "late"}
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_equal [key], r2.keys, "Too early: another copy could still be on its way"
    carry_out_second_removal

    assert_empty r2
    assert_not StoredFile.exists?(key:)
  end

  test "a file that takes the place of another sends that one away" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    old = sample.poster.key

    perform_enqueued_jobs { sample.update! poster: attachable("other.pdf") }

    assert_equal [sample.poster.key], r2.keys
    assert_not_equal old, sample.poster.key
  end

  test "the deletion waits in the transaction that deletes, so that no lost job keeps the file public" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    key = sample.poster.key
    sample.destroy!
    clear_enqueued_jobs

    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }

    assert_empty r2
    assert_not on_disk(key)
  end

  test "a file deleted while it is copied does not stay in R2" do
    sample = Sample.create! poster: attachable("poster.pdf")
    key = sample.poster.key
    file = StoredFile.find_by!(key:)
    # The deletion is carried out before the copy arrives.
    during_the_copy do
      Sample.find(sample.id).destroy!
      StoredFile.find_by!(key:).carry_out
    end

    file.carry_out

    assert_empty r2
    carry_out_second_removal
    assert_not StoredFile.exists?(key:)
  end

  test "a deletion by another process is seen during the copy" do
    sample = Sample.create! poster: attachable("poster.pdf")
    key = sample.poster.key
    # Written past Rails, whose memory of what it has read stays as it would in that case.
    during_the_copy do
      database = ActiveRecord::Base.connection.raw_connection
      database.execute "DELETE FROM active_storage_attachments WHERE blob_id = '#{sample.poster.blob.id}'"
      database.execute "DELETE FROM active_storage_blobs WHERE key = '#{key}'"
    end

    ActiveRecord::Base.cache { StoredFile.find_by!(key:).carry_out }

    assert_empty r2
  end

  test "a file written after its deletion goes too" do
    key = "deletedbefore.pdf"

    2.times do
      perform_enqueued_jobs { public_disk.upload key, StringIO.new("late") }

      assert_not on_disk(key)
      assert StoredFile.exists?(key:), "Each time a second removal has to follow"
    end
    carry_out_second_removal
    assert_not StoredFile.exists?(key:)
  end

  test "a file whose writing was cut is looked at later" do
    freeze_time
    blob = ActiveStorage::Blob.create_before_direct_upload! filename: "a.pdf", byte_size: 1, checksum: "x", service_name: "public"

    assert_equal 1.hour.from_now, StoredFile.find_by!(key: blob.key).due_at
    assert_no_enqueued_jobs only: CarryOutJob
  end

  test "while R2 is refused the board has one incident, and the files follow when one works" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    samples = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }
    assert_equal 2, StoredFile.failed.count
    assert_equal 2, Incident.unsolved.where(kind: "stored_file").sole.times

    Fake::R2Gateway.fail_with nil
    perform_enqueued_jobs { Incident.unsolved.sole.try_again }
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }

    assert_equal samples.map { it.poster.key }.sort, r2.keys.sort
    assert_empty Incident.unsolved
  end

  test "a missing or damaged file is one incident that the success of others does not open again" do
    missing, cut = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }.map { it.poster.key }
    File.delete public_disk.path_for(missing)
    File.write public_disk.path_for(cut), "%PDF"
    Fake::R2Gateway.files = {}
    perform_enqueued_jobs { [missing, cut].each { StoredFile.look_at it, store: "public" } }

    3.times { perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") } }

    assert_equal [missing, cut].sort, StoredFile.failed.pluck(:key).sort
    assert_empty r2.keys & [missing, cut]
    assert_equal [1, 1], Incident.where(kind: "stored_file").map(&:times)
    assert_match(/malmès/, Incident.first.reason)

    # A member closes one without doing anything about it.
    Incident.first.close
    perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    assert_equal 1, Incident.unsolved.count
    assert_equal 2, StoredFile.failed.count

    perform_enqueued_jobs { Sample.find_each(&:destroy!) }
    assert_empty Incident.unsolved
  end

  test "a refused deletion stays an incident while copies work, and the reverse" do
    gone = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    key = gone.poster.key
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    perform_enqueued_jobs { gone.destroy! }
    Fake::R2Gateway.fail_with nil
    incident = Incident.unsolved.sole

    perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    assert_equal [incident], Incident.unsolved
    assert StoredFile.find_by!(key:).failed?

    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    Fake::R2Gateway.fail_with nil
    perform_enqueued_jobs { incident.try_again }
    assert_equal ["StoredFile/copy"], Incident.unsolved.pluck(:key)
    assert_not r2.key?(key)
  end

  test "the incident of the copies stays when the file it names is deleted" do
    gone = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    perform_enqueued_jobs { gone.destroy! }
    first, last = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }
    incident = Incident.unsolved.find_by!(key: "StoredFile/copy")
    assert_equal last.poster.key, incident.record.key

    incident.update! retried_at: Time.current
    perform_enqueued_jobs { last.destroy! }
    assert_equal first.poster.key, incident.reload.record.key
    assert incident.retryable?

    Fake::R2Gateway.fail_with nil
    perform_enqueued_jobs { incident.try_again }
    assert_includes r2.keys, first.poster.key
    assert_equal ["StoredFile/removal"], Incident.unsolved.pluck(:key)
  end

  test "the incident of the copies ends when the last file that failed is deleted" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    assert_equal ["StoredFile/copy"], Incident.unsolved.pluck(:key)

    sample.destroy!
    assert_empty Incident.unsolved
  end

  test "the incident of a damaged file is not given to another" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    other, damaged = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }
    row = StoredFile.find_by!(key: damaged.poster.key)
    File.delete public_disk.path_for(row.key)
    row.try_again
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_equal other.poster.key, Incident.unsolved.find_by!(key: "StoredFile/copy").record.key
    incident = Incident.unsolved.find_by!(key: "StoredFile/#{row.id}")
    perform_enqueued_jobs { damaged.destroy! }

    assert_equal row, incident.reload.record
  end

  test "Cloudflare is asked to forget a public file that was deleted, also after the second removal, and no private one" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") }
    assert_empty EdgePurge.all
    tag = StoredFile.edge_tag_of(sample.poster.key)

    perform_enqueued_jobs { sample.destroy! }
    assert_equal [tag], EdgePurge.pluck(:tag)
    EdgePurge.delete_all
    carry_out_second_removal
    assert_equal [tag], EdgePurge.pluck(:tag)
  end

  private

  def carry_out_second_removal
    travel Claimable::ABANDONED_AFTER + 1.second
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
  end

  def r2 = Fake::R2Gateway.files
  def attachable(filename, content = "%PDF-1.4") = {io: StringIO.new(content), filename:}
  def paths_of(sample) = [sample.letter, sample.poster].select(&:attached?).map { it.service.path_for it.key }

  def during_the_copy(&meanwhile)
    Fake::R2Gateway.class_eval { alias_method :store_at_once, :store }
    Fake::R2Gateway.define_method(:store) do |*args, **options|
      meanwhile.call
      store_at_once(*args, **options)
    end
    @slow = true
  end

  teardown do
    if @slow
      Fake::R2Gateway.class_eval do
        alias_method :store, :store_at_once
        remove_method :store_at_once
      end
    end
  end
end
