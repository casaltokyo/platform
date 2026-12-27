require "test_helper"
require "support/sample_photos"

class SiteFileTest < ActiveSupport::TestCase
  include SamplePhotos

  test "a file is where visitors get it, and goes from there when it is deleted" do
    file = SiteFile.create!(upload: upload(with_ending(".pdf", "%PDF-1.4 prova"), name: "Programa d'estiu.pdf"))
    assert_equal ["Programa d'estiu.pdf", "application/pdf", ".pdf"], [file.name, file.content_type, File.extname(file.key)]

    assert on_disk(file.key)
    assert_equal file.address, file.file.url

    perform_enqueued_jobs { file.destroy! }
    assert_not on_disk(file.key)
  end

  test "the name of a file ends as what is in it" do
    {"programa" => "programa.pdf", "acta.v2" => "acta.v2.pdf", "pagina.html" => "pagina.html.pdf", "PROGRAMA.PDF" => "PROGRAMA.PDF"}.each do |name, shown|
      file = SiteFile.create!(upload: upload(with_ending(".x", "%PDF-1.4 prova"), name:))
      assert_equal [shown, ".pdf", file.key], [file.name, File.extname(file.key), file.file.key]
    end
  end

  test "what is in a file decides whether it is accepted, and not its name" do
    [["programa.pdf", "<script>alert(1)</script>"], ["film.mov", "\0\0\0\x14ftypqt  \0\0\0\0qt  ".b]].each do |name, content|
      file = SiteFile.new(upload: upload(with_ending(".x", content), name:))
      assert_not file.save, name
      assert_match(/no es pot fer servir/, file.errors[:content_type].sole)
      assert_not file.file.attached?, name
    end
  end

  test "a film of any camera that makes MP4 is accepted" do
    %w[isom iso5 avc1 XAVC].each do |brand|
      assert SiteFile.new(wanted: "videos", upload: upload(with_ending(".mp4", "\0\0\0\x18ftyp#{brand}\0\0\0\0isom".b), name: "film.mp4")).valid?, brand
    end
  end

  test "a document of Word that is only a zip by its content is known by its name" do
    zip = "PK\3\4".b + "\0" * 26 + "altres"
    long = "PK\3\4\x14\0\6\0\b\0\0\0!\0".b + "\0" * 12 + [19, 0].pack("vv") + "[Content_Types].xml" + "\0" * 5000
    [zip, long].each { |content| assert SiteFile.new(upload: upload(with_ending(".docx", content), name: "acta.docx")).valid? }
    %w[acta.zip acta.pdf acta.mp4].each { |name| assert_not SiteFile.new(upload: upload(with_ending(".zip", zip), name:)).valid?, name }
  end

  test "a file that is too heavy is refused" do
    path = with_ending(".pdf", "%PDF-1.4 prova")
    File.truncate path, SiteFile::MOST_BYTES + 1

    file = SiteFile.new(upload: upload(path))
    assert_not file.save
    assert_match(/95 MB/, file.errors[:byte_size].sole)
  end
end
