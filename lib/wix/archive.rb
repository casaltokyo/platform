# Copies every file of the old site to the disk of the server. One that is here already is not asked for
# again, so a copy that stopped goes on from where it was.
class Wix::Archive
  TRIES = 4
  TOLD_EVERY = 100

  def initialize(gateway:, test_data:, say:, pause: method(:sleep))
    @gateway, @test_data, @say, @pause = gateway, test_data, say, pause
  end

  # Gives what to print.
  def bring
    listed = files
    here = ArchivedFile.pluck(:outside_id).to_set
    missing = listed.reject { it[:id].in? here }
    missing.each.with_index(1) do |file, number|
      keep file, "#{number} of #{missing.size}"
      @say.call "Files: #{number} of #{missing.size}" if (number % TOLD_EVERY).zero?
    end
    {files: listed.size, files_copied: missing.size, megabytes: listed.sum { it[:byte_size] } / 1.megabyte, files_gone_from_there: (here - listed.pluck(:id)).size}
  end

  private

  def files
    list = @gateway.files
    there = list.items.map { described it }.uniq { it[:id] }
    raise Wix::Importer::Stopped, "The old site has #{list.total} files and gave #{there.size}" if list.total && list.total != there.size
    there
  end

  def described(item)
    kind = item.fetch("mediaType")
    raise Wix::Importer::Stopped, "#{item.fetch("id")} is a file of a kind that nobody has seen in this site: #{kind}" unless kind.in? %w[IMAGE VIDEO DOCUMENT]

    # The texts name a document with its ending, as its address does.
    id = (kind == "DOCUMENT") ? item.fetch("url")[%r{/ugd/([^/?]+)}, 1] : item.fetch("id")
    {id:, kind:, name: item.fetch("displayName"), folder: item["parentFolderId"], byte_size: Integer(item.fetch("sizeInBytes"))}
  end

  # The file is on the disk before its row exists: a row says that the file is here.
  def keep(file, place)
    Tempfile.create("old-site", binmode: true) do |arriving|
      download file, arriving, place
      blob = ActiveStorage::Blob.create_and_upload!(io: arriving, filename: file[:name], content_type: Marcel::MimeType.for(arriving), identify: false, metadata: {analyzed: true})
      ArchivedFile.create!(outside_id: file[:id], name: file[:name], folder: folders[file[:folder]], byte_size: file[:byte_size], file: blob, test_data: @test_data)
    end
  end

  def download(file, arriving, place)
    tries = 0
    begin
      arriving.truncate 0
      arriving.rewind
      @gateway.original file[:kind], file[:id], arriving
      arriving.flush
      raise ApplicationGateway::Unavailable, "it has #{arriving.size} bytes and not #{file[:byte_size]}" unless arriving.size == file[:byte_size]
      arriving.rewind
    rescue ApplicationGateway::Failure => error
      tries += 1
      raise Wix::Importer::Stopped, "File #{place}, #{file[:id]}, did not arrive: #{error.message}. What came before it stays: run this again" if tries == TRIES || error.is_a?(ApplicationGateway::Refused)
      @pause.call tries * 5
      retry
    end
  end

  def folders = @_folders ||= @gateway.folders
end
