require "test_helper"
require "support/sample_bookings"
require "zip"

class GuestListTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @activity.update! asks: %w[allergies children phone photos]
  end

  test "the people are by name, whatever their accents, with the number of each age and what is still owed" do
    confirmed people: [{category: "adult", name: "Zoè Prova"}, {category: "infant", name: "Pau Inventat", age: 4}], name: "Zoè Prova", phone: "090-0000-0000", aprons: 1
    confirmed people: [{category: "adult", name: "Àgata Prova"}], name: "Àgata Prova", phone: "090-0000-0000"
    held people: [{category: "adult", name: "Encara Prova"}], phone: "090-0000-0000"
    list = GuestList.new(@activity)

    assert_equal ["Àgata Prova", "Zoè Prova"], list.bookings.map(&:name)
    assert_equal({"adult" => 2, "infant" => 1}, list.by_band)
    assert_equal [7200, 1], [list.unpaid.sum(&:total), list.answering]
  end

  test "whoever refused photos before is marked by the name, also when the form says yes, and otherwise named with the booking" do
    PhotoRefusal.create! name: "Refusada Prova", email_address: "refusada@example.com", source: "photo_page"
    confirmed people: [{category: "adult", name: "refusada próva", photos_allowed: true}, {category: "adult", name: "Contenta Prova", photos_allowed: true}], phone: "090-0000-0000"
    other = confirmed people: [{category: "adult", name: "Un Altre Nom", photos_allowed: true}], email_address: "refusada@example.com", phone: "090-0000-0000"
    own = confirmed people: [{category: "adult", name: "Dolors Prova", photos_allowed: false}], phone: "090-0000-0000"
    list = GuestList.new(@activity)

    assert_equal ["Dolors Prova", "refusada próva"], list.people.select { list.no_photos? it }.map(&:name).sort
    assert_equal [["Refusada Prova"], []], [other, own].map { list.others_without_photos it }
  end

  test "the file has a row for each person, with the letters of both languages, and what begins like a formula is a text" do
    names = ["=1+1", "+Núria Prova", "-見本 花子", "@Ça i Allà", "\t=2+2"]
    confirmed people: names.map { {category: "adult", name: it, allergies: "=HYPERLINK(\"https://example.com\")"} }, name: "=SUM(A1:A9)", phone: "+81 90 0000 0000"
    sheet, strings = unpack(GuestList::Spreadsheet.new(GuestList.new(@activity), allergies: true).to_s)

    assert_empty sheet.css("f")
    assert_equal %w[s], sheet.css("row:not(:first-child) c[t]").filter_map { it["t"] unless it["t"] == "n" }.uniq
    assert_equal 6, sheet.css("row").size
    ["=SUM(A1:A9)", "=1+1", "+Núria Prova", "-見本 花子", "@Ça i Allà", "=2+2", "=HYPERLINK(\"https://example.com\")", "+81 90 0000 0000"].each { assert_includes strings, it }
  end

  test "the allergies are in the file only when they are asked for" do
    confirmed people: [{category: "adult", name: "Nora Prova", allergies: "Cacauets"}], phone: "090-0000-0000"
    with, without = [true, false].map { |allergies| GuestList::Spreadsheet.new(GuestList.new(@activity), allergies:) }

    assert_equal [true, true], [with.header.include?("Al·lèrgies"), with.rows.flatten.include?("Cacauets")]
    assert_equal [false, false], [without.header.include?("Al·lèrgies"), without.rows.flatten.include?("Cacauets")]
    [with, without].each { |file| assert_equal [file.header.size], file.rows.map(&:size) }
    assert_not_includes unpack(without.to_s).last, "Cacauets"
  end

  test "what is of the whole booking is in one row, also of one with products alone" do
    confirmed adults: 2, aprons: 1, phone: "090-0000-0000", people: Array.new(2) { {category: "adult", name: "Nora #{it}"} }
    file = GuestList::Spreadsheet.new(GuestList.new(@activity), allergies: false)
    total = file.header.index("Import (¥)")
    assert_equal [7200, nil], file.rows.pluck(total)

    @activity.rates.reject(&:product?).each(&:destroy!)
    Booking.destroy_all
    confirmed activity: Activity.find(@activity.id), adults: 0, aprons: 2, phone: "090-0000-0000"
    file = GuestList::Spreadsheet.new(GuestList.new(@activity.reload), allergies: false)
    assert_equal [[2400, "Davantal × 2"]], file.rows.map { it.values_at(total, file.header.index("Productes")) }
  end

  private

  # The cells and all the texts of the file.
  def unpack(file)
    parts = {}
    Zip::File.open_buffer(StringIO.new(file)) { |zip| zip.each { parts[it.name] = it.get_input_stream.read.force_encoding("UTF-8") } }
    [Nokogiri::XML(parts.fetch("xl/worksheets/sheet1.xml")).remove_namespaces!, Nokogiri::XML(parts.fetch("xl/sharedStrings.xml")).remove_namespaces!.css("t").map { it.text.strip }]
  end
end
