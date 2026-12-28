require "test_helper"
require "support/private_lists"

class PrivateFamiliesTest < ActiveSupport::TestCase
  include PrivateLists

  ANSWER = {when: "12/9/2024 21:14:05", email: "mare@example.com", parent: "Prova Mare", language: "Català", photos: "Sí", child_1: "Prova Gran", birth_date_1: "4/3/2018", allergies_1: "Ous"}

  test "a family comes with its children, and reads about the Patufets when it reads" do
    counts = import_private contacts: [old_contact("m", email: "mare@example.com")], files: census(ANSWER.merge(email_2: "pare@example.com", child_2: "Prova Petit", birth_date_2: "2021-10-30"))

    contact = there(:contact, "m")
    assert_equal [["Prova Gran", Date.new(2018, 3, 4), "Ous", true], ["Prova Petit", Date.new(2021, 10, 30), nil, true]], contact.family.children.oldest_first.map { [it.name, it.birth_date, it.allergies, it.photos_allowed?] }
    assert_equal Subscription::SUBJECTS.sort, contact.subjects.sort
    assert_equal [1, 1, 2], counts.values_at(:census_answers, :families_new, :children_new)
  end

  test "a family and a child that were only tried here do not hold the real ones" do
    parent = Contact.for("mare@example.com", name: "Prova Mare")
    family = parent.join_or_begin_family(test_data: true)
    tried = family.children.create!(name: "Prova Gran", birth_date: Date.new(2018, 3, 4), allergies: "Inventades", photos_allowed: false, test_data: true)
    import_private files: census(ANSWER)

    assert_equal family, there(:census, ANSWER[:when])
    assert_not family.reload.test_data
    assert_equal [["Ous", true]], family.children.where(test_data: false).map { [it.allergies, it.photos_allowed] }
    assert_equal ["Inventades", true], [tried.reload.allergies, tried.test_data]
  end

  test "a parent who is only in the census, and tried the site, stays" do
    parent = Contact.for("mare@example.com", name: "Prova Mare", test_data: true)
    import_private files: census(ANSWER)
    assert_equal [false, false], [parent, parent.identity].map { it.reload.test_data }
  end

  test "another adult that an answer names sees no child until a member adds them" do
    merce = contacts(:merce)
    answers = census(ANSWER.merge(email: "nova@example.com", email_2: merce.email_address), ANSWER.merge(when: "1/10/2025 9:00:00", email_2: "pare@example.com"), ANSWER.merge(when: "2/10/2025 9:00:00", email: "sol@example.com"))
    counts = assert_no_changes(-> { [merce.reload.family_id, merce.family.children.count] }) { import_private files: answers }

    assert_equal [3, "2, 3"], counts.values_at(:families_new, :census_lines_with_another_adult)
    assert_equal %w[nova@example.com], there(:census, ANSWER[:when]).contacts.sole.identities.map(&:email_address)
    assert_not Identity.exists?(email_address: "pare@example.com")

    there(:census, "1/10/2025 9:00:00").contacts.sole.add_address "pare@example.com"
    assert_equal "2", import_private(files: answers)[:census_lines_with_another_adult]
  end

  test "a child without a yes to the photos is not in any, also when nobody answered" do
    import_private files: census(ANSWER.merge(photos: "No"), ANSWER.merge(when: "13/9/2024 10:00:00", email: "altra@example.com", photos: nil))

    answers = ["12/9/2024 21:14:05", "13/9/2024 10:00:00"].map { there(:census, it).children.sole }
    assert_equal [[false, false], [nil, false]], answers.map { [it.photos_allowed, it.photos_allowed?] }
    assert_empty Contact.find(Identity.find_by!(email_address: "mare@example.com").contact_id).subscriptions
  end

  test "a child of two adults who answer different things is in no photo, in either family" do
    father = ANSWER.merge(when: "13/9/2024 10:00:00", email: "pare@example.com", email_2: "mare@example.com", photos: "No")
    photos = -> { [ANSWER, father].map { |answer| there(:census, answer[:when]).children.sole.photos_allowed } }
    import_private files: census(ANSWER)
    import_private files: census(ANSWER, father)
    assert_equal [false, false], photos.call

    Child.where(family: there(:census, ANSWER[:when])).find_each { it.update! photos_allowed: true }
    import_private files: census(ANSWER, father)
    assert_equal [true, false], photos.call

    import_private files: census(ANSWER.merge(when: "1/1/2025", email: "x@example.com", photos: nil), father.merge(when: "2/1/2025", email: "y@example.com", email_2: "x@example.com", photos: "Sí"))
    assert_equal [nil, nil], ["1/1/2025", "2/1/2025"].map { there(:census, it).children.sole.photos_allowed }
  end

  test "a later answer adds a child, and can only take the yes away" do
    import_private files: census(ANSWER)
    import_private files: census(ANSWER, ANSWER.merge(when: "1/10/2025 9:00:00", photos: "No", child_2: "Prova Petit", birth_date_2: "30/10/2021"))
    children = there(:census, "12/9/2024 21:14:05").children
    assert_equal [%w[Gran Petit], [false]], [children.oldest_first.map { it.name.split.last }, children.map(&:photos_allowed).uniq]

    import_private files: census(ANSWER, ANSWER.merge(when: "1/10/2025 9:00:00"), ANSWER.merge(when: "2/10/2025 9:00:00", photos: "Sí"))
    assert_equal [false], children.reload.map(&:photos_allowed).uniq
  end

  test "a no counts also when the name of the child is written in another way" do
    import_private files: census(ANSWER, ANSWER.merge(when: "13/9/2024 10:00:00", email: "pare@example.com"))
    without = ANSWER.merge(when: "1/10/2025 9:00:00", email_2: "pare@example.com", photos: "No", child_1: "Gran Prova")
    import_private files: census(ANSWER, ANSWER.merge(when: "13/9/2024 10:00:00", email: "pare@example.com"), without)

    assert_equal [[false, false], [false]], [ANSWER[:when], "13/9/2024 10:00:00"].map { there(:census, it).children.map(&:photos_allowed) }
  end

  test "a second import changes nothing of what the family has changed here" do
    import_private files: census(ANSWER)
    there(:census, ANSWER[:when]).children.sole.update! allergies: "Cap", photos_allowed: false

    assert_equal 1, import_private(files: census(ANSWER))[:families_same]
    assert_equal ["Cap", false], there(:census, ANSWER[:when]).children.sole.then { [it.allergies, it.photos_allowed] }
  end

  test "a family that was deleted does not come back, whether its contact stays or goes" do
    import_private contacts: [old_contact("m", email: "mare@example.com")], files: census(ANSWER)
    there(:contact, "m").family.destroy!
    counts = assert_no_difference(-> { Family.count + Child.count }) { import_private contacts: [old_contact("m", email: "mare@example.com")], files: census(ANSWER) }
    assert_equal 1, counts[:families_deleted_here]

    there(:contact, "m").destroy!
    assert_no_difference(-> { Family.count + Contact.count }) { import_private contacts: [old_contact("m", email: "mare@example.com")], files: census(ANSWER, ANSWER.merge(when: "1/10/2025 9:00:00")) }
  end

  test "an answer that cannot be read is named by its line and column" do
    {birth_date_1: "31/2/2018", photos: "Potser", email: "mare", language: "Klingon", when: nil}.each do |column, wrong|
      assert_stops_privately(/\Acensus.tsv has something in line 3, column #{column}, that cannot be read\z/) { import_private files: census(ANSWER, ANSWER.merge(:when => "1/1/2025", column => wrong)) }
    end
    assert_stops_privately(/\Acensus.tsv has no column parent, photos\z/) { import_private files: {"census.tsv" => "when\temail\tchild_1\tbirth_date_1\n"} }
    assert_stops_privately(/\Acensus.tsv is not saved as UTF-8\z/) { import_private files: {"census.tsv" => "when\t\xE9\n".b} }
  end
end
