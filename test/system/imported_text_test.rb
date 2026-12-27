require "application_system_test_case"
require "support/old_text"

class ImportedTextTest < ApplicationSystemTestCase
  include OldText

  setup do
    # A change is saved after two seconds.
    Capybara.default_max_wait_time = 6
    sign_in members(:anna)
  end
  teardown { Capybara.default_max_wait_time = 2 }

  test "a text of the old site is still the same after a member adds a word to it" do
    post = posts(:calcotada)
    nodes = [paragraph(words("Vine", {type: "BOLD", fontWeightValue: 700}, {type: "COLOR", colorData: {foreground: "#E21C21"}}), words(" a sopar")), node("DIVIDER"),
      node("BULLETED_LIST", item(paragraph("Galets"), paragraph("i cava"))), node("TABLE", row(paragraph("a"), paragraph("b"))),
      paragraph(words("mapa", {type: "LINK", linkData: {link: {url: "https://example.com"}}}))]
    text = Wix::RichContent.new(document(*nodes), name: "Sopar", photos: {}, files: {}, links: Wix::Links.new)
    post.save_draft("ca", seen: post.newest_edition("ca").mark, by: nil, title: "Sopar", blocks: text.blocks)

    visit gestio_post_text_path(post, "ca")
    within "#text-ca" do
      assert_selector "lexxy-editor mark", text: "Vine"
      find("lexxy-editor .lexxy-editor__content[contenteditable=true]").send_keys %i[control end], " nou"
    end
    html = nil
    30.times { (html = Nokogiri::HTML5.fragment(Post.find(post.id).draft_edition("ca").blocks.sole.html)).text.include?("mapa nou") ? break : sleep(0.2) }
    assert_includes html.text, "mapa nou"
    assert_equal "Vine", html.at_css("mark").text
    assert_equal "Vine", html.at_css("strong").text
    assert_equal 1, html.css("hr").size
    assert_equal "Galets<br>i cava", html.at_css("li").inner_html
    assert_equal %w[a b], html.css("td").map { it.text.strip }
    assert_equal "https://example.com", html.at_css("a")["href"]
  end
end
