# Several parts add rows to one table, each in a file of its own: contacts/photos.yml and
# contacts/signups.yml both fill contacts. Rails reads such a folder as one set when the set is
# named after the folder, but fixtures :all would look for the tables contacts_photos and
# contacts_signups. The folder files holds uploads, not rows.
module FixtureFiles
  ROOT = Rails.root.join("test/fixtures")

  def self.sets(tables:, root: ROOT)
    root.glob("**/*.yml").map do |file|
      folder, name = file.relative_path_from(root).sub_ext("").split.map(&:to_s)
      next name if folder == "."
      next if folder.split("/").first == "files"

      tables.include?(folder) ? folder : "#{folder}/#{name}"
    end.compact.uniq
  end
end
