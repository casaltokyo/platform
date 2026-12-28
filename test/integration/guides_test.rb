require "test_helper"

class GuidesTest < ActionDispatch::IntegrationTest
  setup { sign_in members(:anna) }

  test "every guide opens from the list, with its steps and no key left in it" do
    guides = Guide.all
    get gestio_guides_path
    addresses = css_select("main li a").pluck("href")
    assert_equal guides.map { gestio_guide_path(it) }, addresses

    guides.each do |guide|
      get gestio_guide_path(guide)
      assert_response :success
      assert_select "h1", guide.title
      assert_select "main ol > li", guide.tasks.sum { it["steps"].size }
      assert_select "main ol strong, main ol a"
      assert_no_match(/\[\[|\]\]|%\{/, response.parsed_body.at_css("main").text)
    end
  end

  test "every page of the menu is in a guide" do
    entries = WorkspaceMenu.groups.flat_map(&:entries).map { "menu.#{it.name}" } - %w[menu.guides]
    assert_operator entries.size, :>, 30
    assert_empty entries - Guide.all.flat_map(&:texts).flat_map { it.scan(Guide::WORDS).flatten }
  end

  test "a guide that names a text that is not on the screen any more is found" do
    helper = ApplicationController.helpers
    assert_equal "Prem <strong>Desa l&#39;esborrany</strong>.", helper.guide_text("Prem [[texts.show.save]].")
    assert_raises(I18n::MissingTranslationData) { helper.guide_text "Prem [[texts.show.gone]]." }
  end

  # A button can leave its page and its text stay behind in the translations.
  test "every text that a guide names is still used by a page" do
    names = Guide.all.flat_map(&:texts).flat_map { it.scan(Guide::WORDS).flatten }.uniq
    code = Rails.root.glob("app/{views,helpers,controllers,models}/**/*.{erb,rb}").to_h { [it.relative_path_from(Rails.root).to_s, it.read] }
    menu = WorkspaceMenu.groups.flat_map(&:entries).map { "menu.#{it.name}" }

    unused = (names - menu).reject { |name| used?(name, code) }
    assert_empty unused
    %w[texts.show.gone records.posts.gone].each { assert_not used?(it, code) }
  end

  test "an unknown guide is not there" do
    get gestio_guide_path("res")
    assert_response :not_found
  end

  private

  # With its whole key, with a dot in the page of its scope, built from its scope, or as the pages that all the records
  # with texts share.
  def used?(name, code)
    shared = name[/\A(?:\w+\.)?texts\.(.+)/, 1]
    return true if shared && code.any? { |_, text| text.include? "text_words(\"#{shared}\"" }
    return true if name.match?(/\Arecords\.\w+\.\w+\z/) && code["app/views/gestio/records/index.html.erb"].include?("t(\"#{name.split(".").last}\", scope:)")

    *scope, last = name.split(".")
    page = scope.join("/").sub(%r{[^/]+\z}) { "_?#{it}" }
    code.any? do |file, text|
      text.include?("gestio.#{name}") || text.match?(/["'.]#{Regexp.escape scope.join(".")}["']/) || text.include?("\"gestio.#{scope.join(".")}.\#{") ||
        (file.match?(%r{\Aapp/views/gestio/#{page}\.}) && text.match?(/["']\.#{Regexp.escape last}["']/))
    end
  end
end
