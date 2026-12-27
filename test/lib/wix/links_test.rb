require "test_helper"

class Wix::LinksTest < ActiveSupport::TestCase
  setup do
    @links = Wix::Links.new(first_address: "example.wixsite.com/casal")
    @notes = []
  end

  test "a link to the old site gets the new address of the page, in any of its forms" do
    {"https://www.casal.tokyo/p" => "/patufets", "http://casal.tokyo/single-post/cal%C3%A7otada-2026?x=1#a" => "/blog/calcotada-2026", "https://www.casal.tokyo" => "/", "https://www.casal.tokyo/ja/p" => "/patufets",
     "https://example.wixsite.com/casal/qui-som?x=1" => "/qui-som", "http://Example.wixsite.com/casal" => "/", "https://www.casal.tokyo/so/abc" => "/blog"}.each { |old, new| assert_equal new, lead(old), old }
    assert_empty @notes
  end

  test "a link to somewhere else stays as it is" do
    ["https://example.com/a?b=1#c", "mailto:hola@example.com", "tel:+34000", "https://notcasal.tokyo/p"].each { assert_equal it, lead(it) }
    assert_empty @notes
  end

  test "one that a person has to look at is told, and nothing is guessed" do
    assert_equal "/nova", lead("https://www.casal.tokyo/nova")
    assert_equal "https://shoutout.wix.com/so/abc", lead("https://shoutout.wix.com/so/abc")
    # The second is the site of somebody else.
    %w[https://example.wixsite.com/casal/res https://other.wixsite.com/casal/qui-som https://example.wixsite.com/casalqui-som
      https://static.wixstatic.com/media/a.jpg https://docs.usrfiles.com/ugd/a.pdf].each { assert_equal it, lead(it) }
    ["", nil, "http:", "地図：http:", "javascript:alert(1)", "https://sense punt"].each { assert_nil lead(it, words: "mapa"), it.inspect }

    assert_equal [:unknown_address] + [:ends_with_wix] * 6 + [:link_dropped] * 6, @notes.map(&:first)
    assert_equal ["mapa", "mapa", "mapa: http:"], @notes.map(&:last)[7, 3]
  end

  private

  def lead(url, words: nil) = @links.lead(url, words:) { |*note| @notes << note }
end
