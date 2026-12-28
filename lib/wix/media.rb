# The photos and files here of those of the old site. Each has a row in ImportedRecord, also when a member
# has deleted it, so that it does not come back.
class Wix::Media
  attr_reader :links

  def initialize(folder:, test_data:, first_time:)
    @folder, @links, @test_data, @first_time = folder, folder.links, test_data, first_time
  end

  def photos = @_photos ||= ours("Photo")
  def files = @_files ||= ours("SiteFile")

  def photo(old, name:) = find(photos, old, name)
  def file(old, name:) = find(files, old, name)

  # Each one by itself and not in the transaction of the texts, which would keep everybody else from
  # writing for too long. What came stays when the texts stop.
  #
  # Nobody has asked who is in the pictures of a gallery, so a member looks at them first. The others were
  # chosen one by one for a text that is public. What comes later waits too. The galleries come first, so
  # that a picture that is in both waits.
  def bring(texts)
    texts.each { |text| text.galleries.each { |gallery| gallery.pictures.each { |old| bring_photo(old, text, held: true) { album("#{text.id} #{gallery.name}", gallery.name) } } } }
    texts.each { |text| text.pictures.each { |old| bring_photo(old, text, held: !@first_time) { album("year #{text.year}", ["Web antiga", text.year || "pàgines"].join(", ")) } } }
    texts.each { |text| text.files.each { bring_file it, text } }
  end

  def venue(name:, address:)
    row = row_of("venue #{Digest::SHA256.hexdigest [name, address].to_json}")
    return (row.record_id unless row.deleted?) if row.persisted?

    # The site has its name in one language, or in both at once.
    row.update! record: Venue.find_by(name_ca: name, address:) || Venue.create!(name_ca: name, name_ja: name, address:, test_data: @test_data)
    row.record_id
  end

  private

  def ours(type) = ImportedRecord.wix.where(record_type: type).pluck(:outside_id, :record_id).to_h

  def row_of(outside_id) = ImportedRecord.wix.find_or_initialize_by(outside_id:) { it.test_data = @test_data }

  def find(ours, old, name)
    ours[Wix::RichContent.media_id(old)].presence || raise(Wix::RichContent::Refused, "#{name}: #{old} was not brought from the old site")
  end

  # One that is neither in the archive nor in the folder stops the text that shows it.
  def bring_photo(old, text, held:)
    return if photos.key? old
    archived = ArchivedFile.find_by(outside_id: old)
    return if archived && share_photo(old, archived)

    instead = @folder.instead_of(old)
    blob = instead ? instead.open("rb") { Wix::Archive.store it, instead.basename.to_s } : archived&.file&.blob
    return unless blob

    photo = Photo.new(held_at: (Time.current if held), blob:, test_data: @test_data)
    photo.make_preview
    Photo.transaction do
      photo.album = yield
      photo.save!
      row_of(old).update! record: photo
      photos[old] = photo.id
    end
  rescue ActiveRecord::RecordInvalid, Vips::Error => error
    refuse old, text, error
  end

  # A picture that was uploaded there twice is one photo here, so that it waits, or stays away, in every
  # place where it was.
  def share_photo(old, archived)
    first = ImportedRecord.wix.find_by(record_type: "Photo", outside_id: archived.copies.select(:outside_id)) or return

    row_of(old).update! first.slice(:record_type, :record_id, :deleted_at)
    photos[old] = first.record_id
  end

  # Its file reaches the disk after the row is saved, so the row that says that it came is written last.
  def bring_file(old, text)
    return if files.key? old
    path, filename = @folder.instead_of(old)&.then { [it, it.basename.to_s] } || ArchivedFile.find_by(outside_id: old)&.then { [it.path, it.name] }
    return unless path

    file = File.open(path, "rb") { |tempfile| SiteFile.create!(upload: ActionDispatch::Http::UploadedFile.new(tempfile:, filename:), test_data: @test_data) }
    row_of(old).update! record: file
    files[old] = file.id
  rescue ActiveRecord::RecordInvalid => error
    refuse old, text, error
  end

  def refuse(old, text, error)
    raise Wix::Importer::Stopped, "#{text.title}: #{old} cannot be used. #{error.message.squish.delete_suffix(".")}. Put another one in the folder, as files/#{File.basename(old, ".*")} with its own ending"
  end

  # A member can have given it another name, or have deleted it.
  def album(key, name)
    row = row_of("album #{key}")
    return row.record if row.persisted? && !row.deleted?

    row.update! record: Album.create!(name: name.truncate(100), test_data: @test_data), deleted_at: nil
    row.record
  end
end
