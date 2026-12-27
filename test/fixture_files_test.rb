require "test_helper"

class FixtureFilesTest < ActiveSupport::TestCase
  test "files in a folder named after a table fill that table, and other folders are a namespace" do
    Dir.mktmpdir do |root|
      %w[terms.yml contacts/photos.yml contacts/signups.yml active_storage/blobs.yml files/import.yml files/old/import.yml].each do |file|
        FileUtils.mkdir_p File.join(root, File.dirname(file))
        FileUtils.touch File.join(root, file)
      end

      assert_equal %w[active_storage/blobs contacts terms],
        FixtureFiles.sets(tables: %w[contacts terms], root: Pathname(root)).sort
    end
  end
end
