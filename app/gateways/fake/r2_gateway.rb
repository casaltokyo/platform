class Fake::R2Gateway < R2Gateway
  include Fake::Recorder

  # The content of the files, by key.
  class_attribute :files, default: {}

  def self.reset
    super
    self.files = {}
  end

  def store(key, file, checksum:)
    record(:store, key:)
    self.class.files = files.merge(key => file.read)
  end

  def fetch(key, file)
    record(:fetch, key:)
    file.write files.fetch(key) { raise NotThere, key }
  end

  def delete(key)
    record(:delete, key:)
    self.class.files = files.except(key)
  end
end
