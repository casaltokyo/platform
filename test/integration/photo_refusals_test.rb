require "test_helper"
require "support/guarded_forms"
require "support/rate_limits"

class PhotoRefusalsTest < ActionDispatch::IntegrationTest
  include GuardedForms
  include RateLimits

  FRAME = {"Turbo-Frame" => "photo_refusal"}

  test "somebody says no in the page about photos, in either language" do
    {"" => "No vull sortir a les fotos", "/ja" => "写真の掲載を断る"}.each do |language, title|
      get "#{language}/no-vull-sortir-a-les-fotos/formulari", headers: FRAME
      assert_select "turbo-frame#photo_refusal h2", title
      assert_select "form[action='#{language}/no-vull-sortir-a-les-fotos']"
    end

    freeze_time
    refuse "Mercè Prova", "ＭＥＲＣＥ＠example.com"
    refusal = PhotoRefusal.photo_page.sole
    assert_equal ["Mercè Prova", "merce@example.com", "photo_page", Time.current], [refusal.name, refusal.email_address, refusal.source, refusal.created_at]
    assert contacts(:merce).refuses_photos?
  end

  test "the answer is the same for an address that is known, unknown or has said it before" do
    answers = %w[merce@example.com ningu@example.com merce@example.com].map do |address|
      refuse "Algú Altre", address
      assert_redirected_to photo_refusal_path
      follow_redirect!
      response.body
    end

    assert_equal 1, answers.uniq.size
    assert_equal 2, PhotoRefusal.photo_page.count
    assert_equal "Mercè Prova", contacts(:merce).name
  end

  test "it holds again for somebody who had changed their mind" do
    refuse "Mercè Prova", "merce@example.com"
    PhotoRefusal.photo_page.sole.lift by: members(:anna)
    assert_not contacts(:merce).refuses_photos?

    refuse "Mercè Prova", "merce@example.com"
    assert contacts(:merce).refuses_photos?
  end

  test "the form answers while the public site is off" do
    parts(:public_site).switch_off

    get new_photo_refusal_path
    assert_response :success
  end

  test "without a name or an address that can be read nothing is kept" do
    [["", "merce@example.com"], ["Mercè", ""], ["Mercè", "merce"]].each do |name, address|
      assert_no_difference(-> { PhotoRefusal.count }) { refuse name, address }
      assert_response :unprocessable_content
      assert_select "[role=alert] li"
    end
  end

  test "a program is refused, and so is a form in another site" do
    [{answer: nil}, {answer: "invented"}, {origin: "https://example.org"}, {origin: nil}].each do |wrong|
      assert_no_difference(-> { PhotoRefusal.count }) { refuse "Mercè Prova", "merce@example.com", **wrong }
      assert_response :unprocessable_content, wrong.inspect
      assert_select "[role=alert]", /comprovar que ho enviï una persona/
      assert_select "input[name='photo_refusal[name]'][value='Mercè Prova']"
    end
  end

  test "twenty in a minute from one place are the most" do
    with_rate_limits do
      20.times { |number| refuse "Persona #{number}", "persona#{number}@example.com" }
      assert_equal 20, PhotoRefusal.photo_page.count
      assert_no_difference(-> { PhotoRefusal.count }) { refuse "Una més", "mes@example.com" }
      follow_redirect!
      assert_select "[role=alert]", /massa intents/
    end
  end

  test "a refusal for a contact deleted meanwhile is not found" do
    sign_in members(:anna)
    contacts(:roger).destroy!
    assert_no_difference -> { PhotoRefusal.count } do
      post gestio_photo_refusals_path, params: {photo_refusal: {contact_id: contacts(:roger).id, name: "Roger Prova", email_address: ""}}
    end
    assert_response :not_found
  end

  test "a refusal without a name goes back to the board with what is missing" do
    sign_in members(:anna)
    assert_no_difference -> { PhotoRefusal.count } do
      post gestio_photo_refusals_path, params: {photo_refusal: {name: "", email_address: "pere@example.com"}}
    end

    assert_response :unprocessable_content
    assert_select "[role=alert] li", /El nom/
    assert_select "input[value='pere@example.com']"
    assert_select "li", /Roger Prova/
  end

  test "the board writes down who said it, and lifts it when they change their mind" do
    sign_in members(:anna)
    post gestio_photo_refusals_path, params: {photo_refusal: {name: "Pere Prova", email_address: ""}}
    follow_redirect!
    assert_select "li", /Pere Prova.*ho ha apuntat la junta/m

    get gestio_contact_path(contacts(:roger))
    assert_select "#photos p", "No vol sortir a les fotos."
    post css_select("#photos form").sole["action"]
    assert_redirected_to gestio_contact_path(contacts(:roger))
    follow_redirect!
    assert_select "#photos li", /Ho va apuntar Anna Prova/
    assert_not contacts(:roger).refuses_photos?

    form = css_select("#photos form").sole
    post form["action"], params: Rack::Utils.parse_nested_query(form.css("input[type=hidden]").map { "#{it["name"]}=#{it["value"]}" }.join("&"))
    assert_redirected_to gestio_contact_path(contacts(:roger))
    assert contacts(:roger).refuses_photos?
  end

  private

  def refuse(name, email_address, **) = post_guarded(photo_refusal_path, {photo_refusal: {name:, email_address:}}, **)
end
