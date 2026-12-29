require "test_helper"
require "support/sample_photos"

class SocialDraft::PictureTest < ActiveSupport::TestCase
  include SamplePhotos

  # The sizes that each network shows without cutting.
  SIZES = {
    [1700, 2404] => {"instagram" => [1080, 1350], "facebook" => [1639, 2048], "x" => [1536, 2048]},
    [2400, 1600] => {"instagram" => [1080, 720], "facebook" => [2048, 1365], "x" => [2048, 1365]},
    [2000, 500] => {"instagram" => [1080, 566], "facebook" => [2000, 1048], "x" => [2000, 1000]}
  }

  test "each network gets the whole picture in a size of its own" do
    SIZES.each do |(width, height), sizes|
      photo = ready_photo(draw(width, height))
      sizes.each do |network, size|
        picture = picture_for(photo, network)
        assert_equal size, [picture.width, picture.height], "#{width}x#{height} #{network}"
        ratio = Rational(picture.width, picture.height)
        assert_includes SocialDraft::NETWORKS[network].ratios, ratio.to_f

        # Both ends of the drawing are there, and what is around it is white.
        inside = [picture.width * height, picture.height * width].min / width.to_f / height
        left, top = (picture.width - inside * width) / 2, (picture.height - inside * height) / 2
        assert_operator picture.getpoint(left + 6, top + 6)[2], :>, 200
        assert_operator picture.getpoint(picture.width - left - 7, picture.height - top - 7)[1], :>, 120
        assert_equal [255, 255, 255], picture.getpoint(1, picture.height / 2).map(&:round) if left > 4
        assert_equal [255, 255, 255], picture.getpoint(picture.width / 2, 1).map(&:round) if top > 4
      end
    end
  end

  test "it is a JPEG without the place where the photo was taken, and never too heavy" do
    photo = ready_photo(draw(900, 600, position: true))
    noise = Array.new(3) { |seed| Vips::Image.gaussnoise(2280, 2280, sigma: 120, mean: 128, seed:) }.reduce(:bandjoin).cast(:uchar).copy(interpretation: :srgb)
    noise = noise.mutate { it.set_type! GObject::GSTR_TYPE, "exif-ifd3-GPSLatitude", "1/1 2/1 3/1" }
    path = photo.page_versions.last.then { it.file.blob.service.path_for(it.key) }
    File.binwrite path, noise.webpsave_buffer(Q: 95)
    assert_not_empty Vips::Image.new_from_file(path).get_fields.grep(/GPS/)

    SocialDraft::NETWORKS.each_value do |network|
      jpeg = SocialDraft::Picture.new(photo, network).to_jpeg
      assert_operator jpeg.bytesize, :<=, network.most_bytes
      picture = Vips::Image.new_from_buffer(jpeg, "")
      assert_equal "jpegload_buffer", picture.get("vips-loader")
      assert_empty picture.get_fields.grep(/GPS/)
    end
  end

  test "a page that asks twice at once, to show it and to hand it to the phone, gets the picture of one work" do
    photo = ready_photo(draw(1200, 1700))
    pictures = nil

    assert_notifications_count "service_download.active_storage", 1 do
      pictures = 2.times.map { Thread.new { SocialDraft::Picture.new(photo, SocialDraft::NETWORKS["instagram"]).to_jpeg } }.map(&:value)
    end
    assert_equal 1, pictures.uniq.size
    assert_not_equal pictures.first, SocialDraft::Picture.new(photo, SocialDraft::NETWORKS["x"]).to_jpeg
  end

  private

  def picture_for(photo, network) = Vips::Image.new_from_buffer(SocialDraft::Picture.new(photo, SocialDraft::NETWORKS[network]).to_jpeg, "").copy_memory
end
