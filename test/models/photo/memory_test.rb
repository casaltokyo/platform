require "test_helper"
require "support/sample_photos"

class Photo::MemoryTest < ActiveSupport::TestCase
  include SamplePhotos

  # Ruby still collects when somebody asks for it.
  setup { GC.disable }
  teardown { GC.enable }

  test "a picture is out of the memory as soon as its work is done" do
    path = draw(600, 400)
    photo, ready = new_photo(path), ready_photo(path)

    {
      preview: -> { Photo::Arrival.new(path, "a.jpg").preview },
      sizes: -> { Photo::WebVersion.make_all photo, path, mark: Photo::Mark.new("Prova") },
      copy: -> { Photo::Copy.of path },
      receipt: -> { Expense::Arrival.new(upload(path)).picture },
      document: -> { Assistant::Document.new(photo.original.blob).to_part },
      social: -> { SocialDraft::Picture::RECENT.clear && SocialDraft::Picture.new(ready, SocialDraft::NETWORKS["instagram"]).to_jpeg }
    }.each do |name, work|
      GC.start
      before = pictures
      5.times { work.call }
      assert_operator pictures - before, :<, 5, name
    end
  end

  private

  def pictures = ObjectSpace.each_object(Vips::Image).count
end
