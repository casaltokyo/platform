require "test_helper"
require "support/sample_photos"

class PhotoHelperTest < ActionView::TestCase
  include SamplePhotos

  test "a photo is written with its sizes, its shape and its description" do
    photo = ready_photo(draw(1000, 500), description_ca: "Un pessebre", description_ja: "馬小屋の模型")
    medium, large = %i[medium large].map { photo.address it }

    image = image_of photo_tag(photo, sizes: "50vw", class: "w-full")

    assert_equal [medium, "1000", "500", "Un pessebre", "lazy", "async", "w-full"], image.to_h.values_at("src", "width", "height", "alt", "loading", "decoding", "class")
    assert_equal ["#{photo.address(:thumbnail)} 400w", "#{medium} 800w", "#{large} 1000w"], image["srcset"].split(", ")
    assert_nil image["lang"]
    assert_equal "馬小屋の模型", I18n.with_locale(:ja) { image_of(photo_tag(photo))["alt"] }
  end

  test "a screen with three points per pixel is asked for what one with two gets, at each width of the page" do
    photo = ready_photo

    assert_equal "(min-resolution: 2.5dppx) and (min-width: 64rem) 246.667px, (min-resolution: 2.5dppx) 60vw, (min-width: 64rem) 370px, 90vw", image_of(photo_tag(photo, sizes: "(min-width: 64rem) 370px, 90vw"))["sizes"]
    assert_equal "(min-resolution: 2.5dppx) 66.6667vw, 100vw", image_of(photo_tag(photo))["sizes"]
    assert_equal "90vw", image_of(photo_tag(photo, sizes: "90vw", detailed: true))["sizes"]
  end

  test "the first picture of a page does not wait" do
    image = image_of photo_tag(ready_photo, eager: true)

    assert_equal [nil, "high"], image.to_h.values_at("loading", "fetchpriority")
  end

  test "a Japanese page says the Catalan description in Catalan, and a photo without any has an empty one" do
    I18n.with_locale(:ja) do
      assert_equal ["Un pessebre", "ca"], image_of(photo_tag(ready_photo(description_ca: "Un pessebre"))).to_h.values_at("alt", "lang")
      assert_equal ["", nil], image_of(photo_tag(ready_photo)).to_h.values_at("alt", "lang")
    end
  end

  test "a photo that is not ready writes nothing" do
    assert_nil photo_tag(new_photo)
  end

  test "a small photo answers with its largest size, and no other size stands for the social picture" do
    photo = ready_photo(draw(300, 200))

    assert_equal photo.address(:thumbnail), photo.address(:full)
    assert_match(/\.jpg\z/, photo.address(:social))

    photo.web_versions.find(&:social?).destroy!
    assert_nil photo.reload.address(:social)
  end

  private

  def image_of(html) = Nokogiri::HTML5.fragment(html).at("img")
end
