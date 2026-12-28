class Fake::GoogleDriveGateway < GoogleDriveGateway
  include Fake::Recorder

  class_attribute :files, default: []

  def self.reset
    super
    self.files = []
  end

  def list(folder:)
    record(:list, folder:)
    files.select { it[:folder] == folder }.pluck(:entry)
  end

  def activities_folder = "activities"

  def find(mark:, folder:)
    record(:find, mark:, folder:)
    files.find { it[:mark] == mark && it[:folder] == folder }&.fetch(:entry)
  end

  def create_folder(name:, parent:, mark:)
    record(:create_folder, name:, parent:)
    keep Entry.new(id: SecureRandom.uuid, name:, content_type: FOLDER), parent, mark:
  end

  def rename(id, name)
    record(:rename, id:, name:)
    find_by_id id
    self.class.files = files.map { (it[:entry].id == id) ? it.merge(entry: it[:entry].with(name:)) : it }
  end

  def remove(id)
    record(:remove, id:)
    find_by_id id
    self.class.files = files.reject { it[:entry].id == id }
  end

  def read(id, as: nil)
    record(:read, id:, as:)
    find_by_id(id)[:content]
  end

  def upload(file, name:, content_type:, folder:, mark:)
    record(:upload, name:, content_type:, folder:)
    keep Entry.new(id: SecureRandom.uuid, name:, content_type:), folder, file.tap(&:rewind).read, mark:
  end

  private

  def find_by_id(id) = files.find { it[:entry].id == id } || raise(NotThere, "www.googleapis.com: 404 File not found: #{id}.")

  def keep(entry, folder, content = nil, mark:)
    self.class.files += [{entry:, folder:, content:, mark:}]
    entry
  end
end
