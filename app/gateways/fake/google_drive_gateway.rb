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

  def create_folder(name:, parent:)
    record(:create_folder, name:, parent:)
    keep Entry.new(id: SecureRandom.uuid, name:, content_type: FOLDER), parent
  end

  def read(id, as: nil)
    record(:read, id:, as:)
    file = files.find { it[:entry].id == id } or raise Refused, "www.googleapis.com: 404 File not found: #{id}."
    file[:content]
  end

  def upload(file, name:, content_type:, folder:)
    record(:upload, name:, content_type:, folder:)
    keep Entry.new(id: SecureRandom.uuid, name:, content_type:), folder, file.tap(&:rewind).read
  end

  private

  def keep(entry, folder, content = nil)
    self.class.files += [{entry:, folder:, content:}]
    entry
  end
end
