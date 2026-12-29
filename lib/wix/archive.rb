# Copies every file of the old site to the disk of the server. One that is here already is not asked for
# again, so a copy that stopped goes on from where it was.
class Wix::Archive
  TRIES = 4
  FAILURES_IN_A_ROW = 3
  TOLD_EVERY = 100
  # What a phone saves in this format is given in another one, and the size in the list is that of before.
  CONVERTED = /\.hei[cf]\z/i

  # What no list has and the old site refuses. One that is in the list and is refused can come another day.
  attr_reader :lost

  # On the disk before any row says so.
  def self.store(io, filename)
    ActiveStorage::Blob.create_and_upload!(io:, filename:, content_type: Marcel::MimeType.for(io), identify: false, metadata: {analyzed: true})
  end

  def initialize(gateway:, test_data:, say:, pause: method(:sleep))
    @gateway, @test_data, @say, @pause = gateway, test_data, say, pause
  end

  # shown are the files of the texts, each with its kind. Some are in no list, and the old site still gives a few
  # of those.
  def bring(shown: {})
    listed = files
    unlisted = shown.except(*listed.pluck(:id)).map { |id, kind| {id:, kind:, name: id} }
    here = ArchivedFile.pluck(:outside_id).to_set
    missing = [*listed, *unlisted].reject { it[:id].in? here }
    # Outside of the loop, which takes a refusal for a file that is gone.
    @folders = @gateway.folders if missing.any?
    refused, failed, in_a_row = [], [], 0
    missing.each.with_index(1) do |file, number|
      keep file
      in_a_row = 0
      @say.call "Originals: #{number} of #{missing.size}" if (number % TOLD_EVERY).zero?
    rescue ApplicationGateway::Refused => refusal
      refused << file
      @say.call "Not there any more: #{file[:id]} (#{refusal.message})"
    rescue ApplicationGateway::Unavailable => failure
      failed << "#{file[:id]} (#{failure.message})"
      break if (in_a_row += 1) == FAILURES_IN_A_ROW
    end
    raise Wix::Importer::Stopped, "These originals did not arrive: #{failed.join(", ")}. What came stays: run this again" if failed.any?

    @lost = (refused & unlisted).pluck(:id)
    {originals: listed.size, originals_copied: missing.size - refused.size, originals_not_there_any_more: refused.size, megabytes: listed.sum { it[:listed_size] } / 1.megabyte, originals_gone_from_there: (here - [*listed, *unlisted].pluck(:id)).size}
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
    id = (kind == "DOCUMENT") ? Wix::RichContent.media_id(item.fetch("url")) : item.fetch("id")
    {id:, kind:, name: item.fetch("displayName"), folder: item["parentFolderId"], byte_size: (Integer(item.fetch("sizeInBytes")) unless item.fetch("displayName").match?(CONVERTED)), listed_size: Integer(item.fetch("sizeInBytes"))}
  end

  def keep(file)
    Tempfile.create("old-site", binmode: true) do |arriving|
      download file, arriving
      ArchivedFile.create!(outside_id: file[:id], name: file[:name], folder: @folders[file[:folder]], byte_size: arriving.size, file: self.class.store(arriving, file[:name]), test_data: @test_data)
    end
  end

  def download(file, arriving)
    tries = 0
    begin
      arriving.truncate 0
      arriving.rewind
      @gateway.original file[:kind], file[:id], arriving
      arriving.flush
      raise ApplicationGateway::Unavailable, "it has #{arriving.size} bytes and not #{file[:byte_size]}" if file[:byte_size] && arriving.size != file[:byte_size]
      arriving.rewind
    rescue ApplicationGateway::Unavailable
      tries += 1
      raise if tries == TRIES
      @pause.call tries * 5
      retry
    end
  end
end
