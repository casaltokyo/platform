require "test_helper"

class GlossaryTest < ActionDispatch::IntegrationTest
  setup { sign_in members(:anna) }

  test "a member reads the glossary and searches it" do
    get gestio_glossary_entries_path
    assert_select "nav a[href='#{gestio_glossary_entries_path}']", "Glossari"
    assert_equal %w[Casal castell], css_select("#glossary h2").map(&:text)

    get gestio_glossary_entries_path(q: "CASTELL")
    assert_equal %w[castell], css_select("#glossary h2").map(&:text)
    assert_select "main p", /1 paraula amb «CASTELL»/

    get gestio_glossary_entries_path(q: "sardana")
    assert_select "#glossary", 0
    assert_select "main p", /No hi ha cap paraula amb «sardana»/
  end

  test "a member adds, changes and deletes a word" do
    post gestio_glossary_entries_path, params: {glossary_entry: {catalan: "gralla", japanese: "グラリャ", note: ""}}
    follow_redirect!
    assert_select "[role=status]", "«gralla» és al glossari."

    entry = GlossaryEntry.find_by!(key: "gralla")
    patch gestio_glossary_entry_path(entry), params: {glossary_entry: {note: "Un instrument"}}
    assert_equal "Un instrument", entry.reload.note

    delete gestio_glossary_entry_path(entry)
    follow_redirect!
    assert_select "[role=status]", "«gralla» ja no és al glossari."
    assert_equal 2, GlossaryEntry.count
  end

  test "a word that is there already is refused, and what was typed stays" do
    post gestio_glossary_entries_path, params: {glossary_entry: {catalan: "CASTELL", japanese: "城", note: ""}}
    assert_response :unprocessable_content
    assert_select "[role=alert] li", "Paraula en català ja és al glossari"
    assert_select "input[name='glossary_entry[japanese]'][value=城]"

    patch gestio_glossary_entry_path(glossary_entries(:casal)), params: {glossary_entry: {japanese: ""}}
    assert_response :unprocessable_content
    assert_select "[role=alert] li", 1
  end

  test "the page says what the assistant cost this month" do
    get gestio_glossary_entries_path
    assert_select "#cost", /encara no ha fet cap petició/

    travel_to Time.zone.local(2027, 2, 1, 0, 30)
    [[2.0, 1.hour.ago], [1.234, Time.current], [0.1, Time.current]].each do |cost, created_at|
      AssistantCall.create! purpose: "translation", kind: "public", input_tokens: 1, output_tokens: 1, cost:, created_at:
    end
    sign_in members(:anna)
    get gestio_glossary_entries_path
    assert_select "#cost", "Aquest mes l'assistent ha costat 1,33 $, en 2 peticions."
  end
end
