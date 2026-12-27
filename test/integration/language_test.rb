require "test_helper"

class LanguageTest < ActionDispatch::IntegrationTest
  JAPANESE = {"Accept-Language" => "ja,en;q=0.5"}

  test "a browser set to Japanese gets Catalan at the Catalan address" do
    get "/", headers: JAPANESE

    assert_response :success
    assert_select "html[lang=ca]"
    assert_select "h1", /La comunitat catalana/
  end

  test "only the path gives the language, not a parameter" do
    get "/?locale=ja"
    assert_select "html[lang=ca]"

    get "/ja", headers: {"Accept-Language" => "ca"}
    assert_select "html[lang=ja]"
  end

  test "a language the site does not speak is not found" do
    get "/en"
    assert_response :not_found
  end
end
