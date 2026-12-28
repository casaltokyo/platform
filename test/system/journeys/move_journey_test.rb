require "application_system_test_case"
require "support/journey"
require "support/private_lists"
require "support/sample_corrections"

# The site moves from its old home: a first import, weeks of reading, a last import, and somebody who opens an old
# address. All of it is a copy of the old site with invented people.
class MoveJourneyTest < ApplicationSystemTestCase
  include PrivateLists
  include SampleCorrections
  include Journey

  FOLDER = {"addresses.tsv" => "/single-post/festa\t/blog/festa\n/single-post/sopar\t/blog/sopar\n"}

  setup { [Correction, ImportedRecord, CalendarRow, ActivityPair].each(&:delete_all) }

  test "what was at the old site is here, read and corrected, and the last import waits for a person too" do
    the_first_import
    somebody_corrects_it
    somebody_looks_at_the_photos
    the_last_import
    the_new_text_is_approved
    the_old_addresses_lead_here
    the_people_came_too
  end

  private

  def the_first_import
    bring_the_site [old_post("festa", "Festa major", paragraph("Un dinà al parc"), gallery("photo.jpg"))]
    assert_equal ["Festa major", "live"], live("festa").then { [it.title, it.state] }
  end

  def bring_the_site(posts)
    import posts:, files: FOLDER, originals: {"photo.jpg" => File.binread(draw(1200, 800))}
    LegacyAddresses.new.write
  end

  def somebody_corrects_it
    found of("festa"), finding("dinà", "dinar")
    as members(:anna)
    visit gestio_root_path
    open_from_menu "La web", "Correccions"
    accept_confirm { click_on "Aprova-ho i publica-ho tot" }
    assert_text "S'ha publicat 1 text."
  end

  def somebody_looks_at_the_photos
    visit gestio_held_albums_path
    assert_operator Photo.where.not(held_at: nil).count, :>=, 1
    find("main li a", match: :first).click
    accept_confirm { click_on "Ja està mirat: publica les altres" }
    assert_text "ja està mirat"
    assert_empty Photo.where.not(held_at: nil)
    perform_enqueued_jobs
  end

  def the_last_import
    bring_the_site [old_post("festa", "Festa major", paragraph("Un dinà al parc"), gallery("photo.jpg")), old_post("sopar", "Sopar d'hivern", paragraph("Galets i cava"))]
    assert_equal ["draft", nil], of("sopar").then { [it.newest_edition("ca").state, it.live_edition("ca")] }
    assert_equal "<p>Un dinar al parc</p>", body(live("festa"))
  end

  def the_new_text_is_approved
    load_file findings_for(of("sopar"))
    visit gestio_corrections_path
    assert_text "Sopar d'hivern"
    accept_confirm { click_on "Aprova-ho i publica-ho tot" }
    assert_text "S'ha publicat 1 text."
  end

  def the_old_addresses_lead_here
    as_a_visitor
    on_a_phone
    {"/single-post/festa" => ["Festa major", "/blog/festa"], "/ja/single-post/festa" => ["Festa major", "/ja/blog/festa"], "/single-post/sopar" => ["Sopar d'hivern", "/blog/sopar"]}.each do |old, (title, path)|
      visit old
      assert_selector "h1", text: title
      assert_current_path path
    end
    visit "/blog/festa"
    assert_text "Un dinar al parc"
    assert_selector "main img"
  end

  # Who had asked for the newsletter gets it, and who had left does not.
  def the_people_came_too
    import_private contacts: [old_contact("lectora"), old_contact("fora", state: "UNSUBSCRIBED")]
    assert_equal [%w[general activities classes], []], %w[lectora fora].map { Contact.for("#{it}@example.com").subjects }
    assert_empty Fake::PostmarkGateway.sent

    as members(:anna)
    on_a_computer
    visit gestio_contacts_path
    assert_text "Prova lectora"
  end
end
