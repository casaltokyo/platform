require "application_system_test_case"
require "support/sample_photos"

class LookTest < ApplicationSystemTestCase
  include SamplePhotos

  teardown { page.current_window.resize_to 1280, 900 }

  test "a long address in a column stays inside the page of a phone" do
    publish_columns "2", [paragraph(%(<p>El mapa: <a href="https://example.com">https://maps.example.com/#{"abcdefgh" * 6}</a></p>))], [paragraph("<p>Hola</p>")]
    on_a_phone
    visit posts(:calcotada).path

    right = find("article a", text: "maps.example.com").evaluate_script("Math.max(...[...this.getClientRects()].map(line => line.right))")
    assert_operator right, :<=, evaluate_script("document.documentElement.clientWidth")
  end

  test "the photos of a row that lead somewhere end at the same height, also when one has a longer name" do
    photo = ready_photo(draw(600, 400))
    tiles = ["Sant Jordi", "La festa de la castanyada i els panellets de tardor"].map { |caption| [{kind: "picture", photo_id: photo.id, caption:, link: "/blog"}] }
    publish_columns "3", *tiles, [{kind: "picture", photo_id: photo.id}]
    on_a_phone
    visit posts(:calcotada).path

    labels = all("article a span", count: 2)
    assert_equal 1, labels.map { it.evaluate_script("this.getBoundingClientRect().bottom").round }.uniq.size
    assert_operator labels.last.evaluate_script("this.getBoundingClientRect().height"), :>, 60
  end

  test "a field with a list is as high as one to write in" do
    visit new_class_request_path

    assert_equal field_height("Correu electrònic"), field_height("Nivell de català")
  end

  test "a Japanese title breaks between words" do
    posts(:calcotada).save_draft("ja", seen: editions(:calcotada_ja).mark, by: nil, title: "カタルーニャの文化と料理を楽しむ会のお知らせ", blocks: [paragraph("<p>こんにちは</p>")]).publish(by: members(:anna))
    on_a_phone
    visit "/ja#{posts(:calcotada).path}"

    lines = find("h1").evaluate_script(<<~JS)
      (() => {
        const text = this.firstChild, range = document.createRange(), lines = {}
        for (let i = 0; i < text.length; i++) {
          range.setStart(text, i)
          range.setEnd(text, i + 1)
          const top = Math.round(range.getBoundingClientRect().top)
          lines[top] = (lines[top] || "") + text.data[i]
        }
        return Object.values(lines)
      })()
    JS
    assert_operator lines.size, :>, 1
    assert_empty %w[カタルーニャ 文化 料理 楽しむ お知らせ].reject { |word| lines.any? { it.include? word } }
  end

  test "each entry of a Japanese list in the menu stays on one line" do
    visit "/ja"
    find_button("子供のカザル").hover

    heights = all("header nav li li a", minimum: 2).map { it.native.rect.height }
    assert_operator heights.max, :<, 40
  end

  test "a small photo in the row that a phone gives the third column is in its middle" do
    publish_columns "3", *[600, 600, 120].map { |width| [{kind: "picture", photo_id: ready_photo(draw(width, 100)).id, size: "medium"}] }
    on_a_phone
    visit posts(:calcotada).path

    left, right = all("article figure", count: 3).last.find("img").evaluate_script("(({left, right}) => [left, document.documentElement.clientWidth - right])(this.getBoundingClientRect())")
    assert_in_delta left, right, 2
  end

  test "the day of the next activity is above its poster on a phone, beside it on a computer, and always in one piece" do
    activities(:chestnuts).update! starts_at: "2126-10-20T16:00", ends_at: "2126-10-20T22:00", sign_up_closes_at: nil, poster: ready_photo(draw(600, 400))
    Activity.where.not(id: activities(:chestnuts)).update_all hidden_at: Time.current
    visit activities_path

    {320 => ["top", "bottom"], 640 => ["left", "right"], 1280 => ["left", "right"]}.each do |width, (start, finish)|
      page.current_window.resize_to width, 900
      day, poster = place_of("time"), place_of("img")
      first, second = (width == 320) ? [day, poster] : [poster, day]
      assert_operator first[finish], :<=, second[start], width
      assert_operator place_of("time span", text: /\A20\z/)["right"], :<=, place_of("time span", text: /\Aoctubre/)["left"], width
      assert_operator place_of("time span", text: /\Aoctubre/)["right"], :<=, day["right"], width
    end
  end

  test "the day of the next activity is red on a Sunday and blue on a Saturday" do
    Activity.where.not(id: activities(:chestnuts)).update_all hidden_at: Time.current
    colours = {"01" => "rgba(0, 0, 0, 1)", "02" => "rgba(0, 46, 93, 1)", "03" => "rgba(226, 28, 33, 1)"}.map do |day, colour|
      activities(:chestnuts).update! starts_at: "2126-11-#{day}T16:00", ends_at: "2126-11-#{day}T22:00"
      visit activities_path
      assert_selector "#upcoming + ul time", text: day.to_i
      [colour, find("#upcoming + ul time").native.css_value("color")]
    end
    colours.each { |expected, seen| assert_equal expected, seen }
  end

  test "the button that creates an activity is as high as any other" do
    sign_in members(:anna)
    visit gestio_activities_path

    assert_operator find_button("Crea l'activitat").native.rect.height, :<, 50
  end

  private

  def on_a_phone = page.current_window.resize_to(390, 844)
  def place_of(element, **) = find("#upcoming + ul li:first-child #{element}", **).evaluate_script("this.getBoundingClientRect().toJSON()")
  def field_height(name) = find_field(name).native.rect.height
  def paragraph(body) = {kind: "text", body:}

  def publish_columns(count, *columns)
    post = posts(:calcotada)
    post.save_draft("ca", seen: editions(:calcotada_ca).mark, by: nil, title: "Calçotada", blocks: [{kind: "columns", count:, columns:}]).publish(by: members(:anna))
  end
end
