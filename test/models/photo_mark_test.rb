require "test_helper"

class PhotoMarkTest < ActiveSupport::TestCase
  test "the band is readable in the smallest size and covers little of any" do
    {[400, 267] => 22..22, [400, 1200] => 22..22, [2280, 1520] => 64..73, [1200, 630] => 30..40, [120, 30] => 1..6, [18, 1200] => 1..22}.each do |(width, height), covered|
      assert_includes covered, height_of_band(marked(width, height)), "#{width} x #{height}"
    end
  end

  test "the longest name that is allowed fits in the smallest size without getting smaller" do
    assert_equal 22, height_of_band(marked(400, 267, "Maria Montserrat Inventada de la Prova ab"))
  end

  test "a name can have any letter, and a picture any colours" do
    assert_equal [400, 267], marked(400, 267, "<b>Pau & 花子</b>").size
    grey = (Vips::Image.black(400, 267) + 128).cast(:uchar).copy(interpretation: :"b-w")
    assert_equal [3, 4], [grey, plain(400, 267).bandjoin(100)].map { Photo::Mark.new("Pau").put_on(it).bands }
  end

  private

  def plain(width, height) = (Vips::Image.black(width, height, bands: 3) + 255).cast(:uchar).copy(interpretation: :srgb)
  def marked(width, height, name = "Dolors Prova") = Photo::Mark.new(name).put_on(plain(width, height))

  # White is what the band leaves in sight.
  def height_of_band(picture)
    _, top, _, height = picture.find_trim(threshold: 10, background: [255, 255, 255])
    assert_equal picture.height, top + height
    height
  end
end
