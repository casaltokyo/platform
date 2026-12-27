class Fake::R2Gateway < R2Gateway
  include Fake::Recorder

  # The files by key, each with its content and headers.
  class_attribute :files, default: {}

  def self.reset
    super
    self.files = {}
  end

  def store(key, file, checksum:, headers:)
    record(:store, key:)
    self.class.files = files.merge(key => {content: file.read, headers:})
  end

  def delete(key)
    record(:delete, key:)
    self.class.files = files.except(key)
  end
end
