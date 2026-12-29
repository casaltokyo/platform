require "test_helper"

class Wix::ArchiveTest < ActiveSupport::TestCase
  PDF = "%PDF-1.4\n%%EOF\n"
  FILM = "\0\0\0\x18ftypisom\0\0\0\0isom".b

  setup { Fake::WixGateway.originals = {"sun~mv2.jpg" => Fake::WixGateway.drawn("sun"), "film" => FILM, "abc_1.pdf" => PDF} }

  test "every file is copied to the private store, with its name and the folder where it was" do
    list = %w[abc_1.pdf film sun~mv2.jpg]
    Fake::WixGateway.old_files = Fake::WixGateway.originals.map { |id, content| Fake::WixGateway.described(id, content, **((id == "abc_1.pdf") ? {id: "other"} : {})) }
    result = bring

    assert_equal({originals: 3, originals_copied: 3, originals_not_there_any_more: 0, megabytes: 0, originals_gone_from_there: 0}, result)
    assert_equal list, ArchivedFile.order(:outside_id).pluck(:outside_id)
    ArchivedFile.find_each do |archived|
      assert_equal Fake::WixGateway.originals.fetch(archived.outside_id), archived.file.download
      assert_equal ["Festes / 2022", "Foto #{archived.outside_id}", archived.file.byte_size], [archived.folder, archived.name, archived.byte_size]
      assert_not_equal StoredFile::PUBLIC, archived.file.blob.service_name
    end
    assert_equal %w[DOCUMENT IMAGE VIDEO], originals_asked.pluck(:kind).sort
  end

  test "an original that does not arrive whole stops the import after the others came, and the next one asks for nothing twice" do
    Fake::WixGateway.old_files = Fake::WixGateway.originals.map { |id, content| Fake::WixGateway.described(id, content, **((id == "film") ? {sizeInBytes: "999"} : {})) }
    pauses = []
    error = assert_raises(Wix::Importer::Stopped) { bring(pause: pauses.method(:<<)) }

    assert_match(/\AThese originals did not arrive: film \(it has \d+ bytes and not 999\)\. .*run this again/, error.message)
    assert_equal [[5, 10, 15], %w[sun~mv2.jpg film film film film abc_1.pdf]], [pauses, originals_asked.pluck(:id)]
    assert_equal %w[abc_1.pdf sun~mv2.jpg], ArchivedFile.order(:outside_id).pluck(:outside_id)

    Fake::WixGateway.old_files = nil
    Fake::WixGateway.sent.clear
    assert_equal [3, 1], bring.values_at(:originals, :originals_copied)
    assert_equal %w[film], originals_asked.pluck(:id)

    Fake::WixGateway.sent.clear
    assert_equal 0, bring[:originals_copied]
    assert_equal [:files], Fake::WixGateway.sent.pluck(:call)
  end

  test "a photo of a phone comes in another format than the one that is listed, and keeps the size that it has here" do
    Fake::WixGateway.old_files = [Fake::WixGateway.described("sun~mv2.jpg", "", displayName: "IMG_1.HEIC", sizeInBytes: "999")]

    assert_equal 1, bring[:originals_copied]
    assert_equal Fake::WixGateway.originals["sun~mv2.jpg"].bytesize, ArchivedFile.sole.byte_size
  end

  test "three originals in a row that do not arrive stop the copy, and one between them does not" do
    ids = %w[a b good c d e never]
    Fake::WixGateway.originals = ids.index_with { it }
    Fake::WixGateway.old_files = ids.map { |id| Fake::WixGateway.described(id, id, **((id == "good") ? {} : {sizeInBytes: "999"})) }

    assert_match(/arrive: a \(.*b \(.*c \(.*d \(.*e \(/, assert_raises(Wix::Importer::Stopped) { bring }.message)
    assert_equal ids - %w[never], originals_asked.pluck(:id).uniq
    assert_equal ["good"], ArchivedFile.pluck(:outside_id)
  end

  test "an original that arrives at the second try is whole" do
    broken = Fake::WixGateway.originals.keys
    gateway = Fake::WixGateway.new
    gateway.define_singleton_method(:original) do |kind, id, file|
      next super(kind, id, file) unless broken.delete(id)
      file.write "x" * 100
      raise ApplicationGateway::Unavailable, "gone"
    end
    bring(gateway:)

    assert_equal Fake::WixGateway.originals.values.map(&:b).sort, ArchivedFile.all.map { it.file.download }.sort
  end

  test "an original that the site does not give any more is named and counted, and does not stop the others" do
    gateway = Fake::WixGateway.new
    asked = []
    gateway.define_singleton_method(:original) do |kind, id, file|
      asked << id
      raise ApplicationGateway::Refused, "404" if id == "film"
      super(kind, id, file)
    end
    said = []

    assert_equal [3, 2, 1], bring(gateway:, say: said.method(:<<)).values_at(:originals, :originals_copied, :originals_not_there_any_more)
    assert_equal ["Not there any more: film (404)"], said
    assert_equal %w[sun~mv2.jpg film abc_1.pdf], asked
    assert_equal %w[abc_1.pdf sun~mv2.jpg], ArchivedFile.order(:outside_id).pluck(:outside_id)
  end

  test "a refusal of the folders is no file that is gone, and nothing is asked for" do
    gateway = Fake::WixGateway.new
    gateway.define_singleton_method(:folders) { raise ApplicationGateway::Refused, "403" }

    assert_raises(ApplicationGateway::Refused) { bring(gateway:) }
    assert_empty originals_asked
  end

  test "a file that the list names twice comes once" do
    Fake::WixGateway.totals = {files: nil}
    Fake::WixGateway.old_files = [Fake::WixGateway.described("film", FILM)] * 2
    assert_equal [1, 1], bring.values_at(:originals, :originals_copied)
  end

  test "a list that is not as long as the site says, or has a kind that nobody has seen, stops before anything comes" do
    Fake::WixGateway.totals = {files: 4}
    assert_match(/has 4 files and gave 3/, assert_raises(Wix::Importer::Stopped) { bring }.message)

    Fake::WixGateway.totals = {}
    Fake::WixGateway.old_files = [Fake::WixGateway.described("song", "x", mediaType: "AUDIO")]
    assert_match(/song is a file of a kind .*: AUDIO/, assert_raises(Wix::Importer::Stopped) { bring }.message)
    assert_empty ArchivedFile.all
  end

  test "a file that is gone from the old site stays here" do
    bring
    Fake::WixGateway.originals = Fake::WixGateway.originals.except("film")

    assert_equal [2, 0, 1], bring.values_at(:originals, :originals_copied, :originals_gone_from_there)
    assert_equal FILM, ArchivedFile.find_by!(outside_id: "film").file.download
  end

  private

  def bring(gateway: WixGateway.current(part: nil), pause: ->(_) {}, say: ->(_) {}) = Wix::Archive.new(gateway:, test_data: true, say:, pause:).bring
  def originals_asked = Fake::WixGateway.sent.select { it[:call] == :original }
end
