require "test_helper"
require "rake"
require "support/sample_photos"

class FilesTaskTest < ActiveSupport::TestCase
  include SamplePhotos

  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("files:restore") }

  test "a server that lost its disk gets every file of a photo back, and it is shown as before" do
    ActiveStorage::Attachment.delete_all
    ActiveStorage::Blob.delete_all
    photo = ready_photo
    files = ActiveStorage::Blob.all.map { it.service.path_for it.key }
    contents = files.map { File.binread it }
    files.each { File.delete it }

    assert_equal "#{files.size} files came back from R2.\n", capture_io { Rake::Task["files:restore"].execute }.first
    assert_operator files.size, :>=, 3
    assert_equal contents, files.map { File.binread it }
    assert_equal "0 files came back from R2.\n", capture_io { Rake::Task["files:restore"].execute }.first

    File.delete photo.original.service.path_for(photo.original.key)
    Fake::R2Gateway.files = {}
    output = capture_io { assert_raises(SystemExit) { Rake::Task["files:restore"].execute } }
    assert_equal ["0 files came back from R2.\n", "1 are not there either:\n#{photo.original.key} Photo #{photo.id}\n"], output
  end
end
