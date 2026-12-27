require "test_helper"
require "support/sample_photos"

class PublicFileTest < ActiveSupport::TestCase
  include SamplePhotos

  class Sample < ApplicationRecord
    self.table_name = "public_file_test_samples"

    has_one_attached :letter
    has_one_attached :poster, service: :public
  end

  setup do
    ActiveRecord::Base.connection.create_table(:public_file_test_samples, id: :string) { it.timestamps }
    Sample.reset_column_information
  end

  test "a file attached to the public store reaches R2, and a file that names no store does not" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf"), letter: attachable("letter.pdf") }

    assert_equal [sample.poster.key], r2.keys
    assert_equal "%PDF-1.4", r2[sample.poster.key][:content]
    assert_equal ["public", "test"], [sample.poster.blob.service_name, sample.letter.blob.service_name]
    assert PublicFile.find_by!(key: sample.poster.key).done?
    assert_nil PublicFile.find_by(key: sample.letter.key)
    assert_equal "/fitxers-publics/#{sample.poster.key}", sample.poster.url
    assert sample.poster.key.end_with?(".pdf")
  end

  test "browsers keep a public file for one day, and one that could run in them is a download" do
    sample = perform_enqueued_jobs { Sample.create! poster: {io: StringIO.new("<svg xmlns='http://www.w3.org/2000/svg'/>"), filename: "a.svg"} }

    headers = r2.fetch(sample.poster.key)[:headers]
    assert_equal ["public, max-age=86400", "application/octet-stream"], headers.values_at("Cache-Control", "Content-Type")
    assert_match(/\Aattachment;/, headers["Content-Disposition"])
  end

  test "a deleted file leaves the disk, R2 and the table" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    key = sample.poster.key
    assert on_disk(key)

    perform_enqueued_jobs { Sample.find(sample.id).destroy! }

    assert_not on_disk(key)
    assert_empty r2
    carry_out_second_removal
    assert_not PublicFile.exists?(key:)
  end

  test "a copy that arrives after the deletion, and whose worker died, is removed too" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    key = sample.poster.key
    perform_enqueued_jobs { sample.destroy! }
    assert_empty r2

    Fake::R2Gateway.files = {key => {content: "late"}}
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_equal [key], r2.keys, "Too early: another copy could still be on its way"
    carry_out_second_removal

    assert_empty r2
    assert_not PublicFile.exists?(key:)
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
    file = PublicFile.find_by!(key:)
    # The deletion is carried out before the copy arrives.
    during_the_copy do
      Sample.find(sample.id).destroy!
      PublicFile.find_by!(key:).carry_out
    end

    file.carry_out

    assert_empty r2
    carry_out_second_removal
    assert_not PublicFile.exists?(key:)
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

    ActiveRecord::Base.cache { PublicFile.find_by!(key:).carry_out }

    assert_empty r2
  end

  test "a file written after its deletion goes too" do
    key = "deletedbefore.pdf"

    2.times do
      perform_enqueued_jobs { public_disk.upload key, StringIO.new("late") }

      assert_not on_disk(key)
      assert PublicFile.exists?(key:), "Each time a second removal has to follow"
    end
    carry_out_second_removal
    assert_not PublicFile.exists?(key:)
  end

  test "a file whose writing was cut is looked at later" do
    freeze_time
    blob = ActiveStorage::Blob.create_before_direct_upload! filename: "a.pdf", byte_size: 1, checksum: "x", service_name: "public"

    assert_equal 1.hour.from_now, PublicFile.find_by!(key: blob.key).due_at
    assert_no_enqueued_jobs only: CarryOutJob
  end

  test "while R2 is refused the board has one incident, and the files follow when one works" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    samples = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }
    assert_equal 2, PublicFile.failed.count
    assert_equal 2, Incident.unsolved.where(kind: "public_file").sole.times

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
    perform_enqueued_jobs { [missing, cut].each { PublicFile.look_at it } }

    3.times { perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") } }

    assert_equal [missing, cut].sort, PublicFile.failed.pluck(:key).sort
    assert_empty r2.keys & [missing, cut]
    assert_equal [1, 1], Incident.where(kind: "public_file").map(&:times)
    assert_match(/malmès/, Incident.first.reason)

    # A member closes one without doing anything about it.
    Incident.first.close
    perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    assert_equal 1, Incident.unsolved.count
    assert_equal 2, PublicFile.failed.count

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
    assert PublicFile.find_by!(key:).failed?

    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    Fake::R2Gateway.fail_with nil
    perform_enqueued_jobs { incident.try_again }
    assert_equal ["PublicFile/copy"], Incident.unsolved.pluck(:key)
    assert_not r2.key?(key)
  end

  test "the incident of the copies stays when the file it names is deleted" do
    gone = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    perform_enqueued_jobs { gone.destroy! }
    first, last = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }
    incident = Incident.unsolved.find_by!(key: "PublicFile/copy")
    assert_equal last.poster.key, incident.record.key

    incident.update! retried_at: Time.current
    perform_enqueued_jobs { last.destroy! }
    assert_equal first.poster.key, incident.reload.record.key
    assert incident.retryable?

    Fake::R2Gateway.fail_with nil
    perform_enqueued_jobs { incident.try_again }
    assert_includes r2.keys, first.poster.key
    assert_equal ["PublicFile/removal"], Incident.unsolved.pluck(:key)
  end

  test "the incident of the copies ends when the last file that failed is deleted" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    assert_equal ["PublicFile/copy"], Incident.unsolved.pluck(:key)

    sample.destroy!
    assert_empty Incident.unsolved
  end

  test "the incident of a damaged file is not given to another" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    other, damaged = perform_enqueued_jobs { Array.new(2) { Sample.create! poster: attachable("poster.pdf") } }
    row = PublicFile.find_by!(key: damaged.poster.key)
    File.delete public_disk.path_for(row.key)
    row.try_again
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_equal other.poster.key, Incident.unsolved.find_by!(key: "PublicFile/copy").record.key
    incident = Incident.unsolved.find_by!(key: "PublicFile/#{row.id}")
    perform_enqueued_jobs { damaged.destroy! }

    assert_equal row, incident.reload.record
  end

  test "Cloudflare forgets the address after a copy and after a deletion" do
    sample = perform_enqueued_jobs { Sample.create! poster: attachable("poster.pdf") }
    address = sample.poster.url
    perform_enqueued_jobs { sample.destroy! }

    assert_equal [["purge_cache", {files: [address]}, "POST"]] * 2, Fake::CloudflareGateway.sent.map { it.values_at(:path, :body, :method) }
  end

  private

  def carry_out_second_removal
    travel Claimable::ABANDONED_AFTER + 1.second
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
  end

  def r2 = Fake::R2Gateway.files
  def attachable(filename) = {io: StringIO.new("%PDF-1.4"), filename:}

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
