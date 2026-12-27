require "test_helper"
require "support/query_count"
require "support/sample_bookings"

class ContactsTest < ActionDispatch::IntegrationTest
  include QueryCount
  include SampleBookings

  setup do
    sign_in members(:anna)
    @merce = contacts(:merce)
  end

  test "a member adds a contact, changes it and deletes it" do
    post gestio_contacts_path, params: {contact: {name: "Pere Prova", email_address: "pere@example.com", phone: "", language: "ja", roles: ["", "teacher"]}}
    pere = Identity.find_by!(email_address: "pere@example.com").contact
    assert_redirected_to gestio_contact_path(pere)
    follow_redirect!
    assert_select "h1", "Pere Prova"
    assert_select "dd", "Professorat"

    patch gestio_contact_path(pere), params: {settings_read: pere.settings_read, contact: {name: "Pere Prova", email_address: "pere@example.com", phone: "03-0000-0000", language: "", roles: [""]}}
    assert_equal ["03-0000-0000", nil, []], pere.reload.then { [it.phone, it.language, it.roles] }

    delete gestio_contact_path(pere)
    follow_redirect!
    assert_select "[role=status]", "El contacte s'ha esborrat."
    assert_not Contact.exists?(pere.id)
  end

  test "a contact who still has to come to an activity is not deleted, and the page says why" do
    booking = held
    delete gestio_contact_path(booking.contact)
    assert_redirected_to gestio_contact_path(booking.contact)
    follow_redirect!
    assert_select "[role=alert]", /té una inscripció/
    assert Contact.exists?(booking.contact_id)
  end

  test "an address of somebody else is refused, and what was typed stays" do
    post gestio_contacts_path, params: {contact: {name: "Una altra", email_address: "merce@example.com", phone: "", language: "", roles: [""]}}

    assert_response :unprocessable_content
    assert_select "[role=alert] li", "Correu ja és d'un altre contacte. Si són la mateixa persona, ajunta'ls."
    assert_select "input[name='contact[name]'][value='Una altra']"

    post gestio_contacts_path, params: {contact: {name: "Una altra", email_address: "no", phone: "x", language: "", roles: [""]}}
    assert_response :unprocessable_content
    assert_equal ["Correu no és vàlid", "Telèfon no és vàlid"], css_select("[role=alert] li").map { it.text.squish }.sort
  end

  test "the name that is searched is in no address" do
    get gestio_contacts_path
    assert_select "turbo-frame#contact_search form[method=post][action='#{gestio_contact_search_path}']"
    post gestio_contact_search_path, params: {query: "MERCE"}

    assert_response :success
    assert_select "turbo-frame#contact_search li h2", "Mercè Prova"
    assert_select "[role=status]", /1 contacte amb «MERCE»/
  end

  test "the list is cut in pages, and asks for all the people at once" do
    get gestio_contacts_path
    before = queries { get gestio_contacts_path }
    50.times { |number| Contact.create! name: "Persona #{number}", email_address: "persona#{number}@example.com" }

    assert_equal before, queries { get gestio_contacts_path }
    assert_select "turbo-frame li h2", 50
    get gestio_contacts_path(page: 2)
    assert_select "turbo-frame li h2", 3
  end

  test "another address is added and removed" do
    post gestio_contact_addresses_path(@merce), params: {email_address: "jordi@example.com"}
    assert_equal "Aquesta adreça ja és d'un altre contacte. Si són la mateixa persona, ajunta'ls.", flash[:alert]
    post gestio_contact_addresses_path(@merce), params: {email_address: "merce@third.example.com"}
    follow_redirect!
    assert_select "li", /merce@third.example.com/

    delete gestio_contact_address_path(@merce, identities(:merce_work))
    assert_equal %w[merce@example.com merce@third.example.com], @merce.identities.map(&:email_address).sort
  end

  test "two contacts are joined after somebody has seen both" do
    double = Contact.create!(name: "mercè  prova", email_address: "m.prova@example.com")
    double.photo_refusals.create! name: "Mercè Prova", source: "message"

    get new_gestio_contact_merge_path(@merce)
    assert_select "li a[href=?]", new_gestio_contact_merge_path(@merce, other: double)
    post gestio_contact_search_path, params: {query: "prova", merge_into: @merce.id}
    assert_select "li a[href=?]", new_gestio_contact_merge_path(@merce, other: double)
    assert_select "li a[href=?]", new_gestio_contact_merge_path(@merce, other: @merce), 0

    get new_gestio_contact_merge_path(@merce, other: double)
    assert_select "section", text: /Es queda.*merce@example.com/m, count: 1
    assert_select "section", text: /Hi desapareix.*No vol sortir a les fotos/m, count: 1
    post gestio_contact_merge_path(@merce), params: {other: double.id}
    follow_redirect!

    assert_select "#photos p", "No vol sortir a les fotos."
    assert_not Contact.exists?(double.id)
    post gestio_contact_merge_path(@merce), params: {other: @merce.id}
    assert_response :not_found
  end

  test "what somebody accepted can be read as it was then" do
    questions = Consent.missing(:data_abroad, language: "ca")
    Consent.give @merce, questions, answer: Consent.read_in(questions), form: "sign_up"
    get gestio_contact_path(@merce)
    assert_select "#consents h3"
    assert_select "#consents p", {text: /sense entrar-hi/, count: 0}
    Consent.give @merce, questions, answer: Consent.read_in(questions), form: "sign_up", proven: false
    get gestio_contact_path(@merce)
    assert_select "#consents p", {text: /sense entrar-hi/, count: 1}
    policy = legal_texts(:privacy)
    policy.save_draft("ca", seen: policy.newest_edition("ca").mark, by: members(:anna), title: "Una altra política", blocks: [{kind: "text", body: "<p>Tot nou.</p>"}]).publish(by: members(:anna))

    get gestio_contact_path(@merce)
    assert_select "#consents li", /El text ha canviat des de llavors/
    get css_select("#consents a").last["href"]
    assert_select "article", /Política de privacitat.*Desem les dades\./m
  end

  test "a family is started from a contact, and the other parent sees the same children" do
    post gestio_contact_family_path(contacts(:roger))
    family = contacts(:roger).reload.family
    assert_redirected_to gestio_family_path(family)

    post gestio_family_children_path(family), params: {child: {name: "Nil Inventat", birth_date: "2022-03-04", allergies: "", photos_allowed: "false"}}
    post gestio_family_adults_path(family), params: {adult: {name: "Núria Prova", email_address: "nuria@example.com"}}
    get gestio_family_path(Contact.for("nuria@example.com").family)
    assert_select "h3", "Nil Inventat"
    assert_select "li", /No pot sortir a les fotos \(resposta del/

    post gestio_contact_family_path(contacts(:roger))
    assert_redirected_to gestio_family_path(family)
  end

  test "an adult with an address that cannot be is not added" do
    assert_no_difference -> { Contact.count } do
      post gestio_family_adults_path(families(:patufet)), params: {adult: {name: "Núria Prova", email_address: "nuria"}}
    end
    assert_match(/Correu/, flash[:alert])
  end

  test "somebody of another family is not taken from it, and the last adult stays" do
    family = families(:patufet)
    contacts(:roger).update! family: Family.new, email_address: "roger@example.com"
    post gestio_family_adults_path(family), params: {adult: {name: "", email_address: "roger@example.com"}}
    assert_match(/ja és d'una altra família/, flash[:alert])

    delete gestio_family_adult_path(family, contacts(:jordi))
    assert_nil contacts(:jordi).reload.family
    delete gestio_family_adult_path(family, @merce)
    assert_match(/És l'últim adult/, flash[:alert])
    assert_equal family, @merce.reload.family
  end

  test "a form opened before somebody else withdrew the photos of a child does not give them back, and keeps what was typed" do
    family, pau = families(:patufet), children(:pau)
    get edit_gestio_family_child_path(family, pau)
    other = Child.find(pau.id)
    assert other.save_settings({photos_allowed: false}, read: other.settings_read, by: members(:bernat))
    typed = {name: "Pau Inventat", birth_date: "2020-02-03", allergies: "Cap", photos_allowed: "true"}

    assert_difference -> { AccessRecord.where(child: pau, member: members(:anna)).count } do
      patch gestio_family_child_path(family, pau), params: {settings_read:, child: typed}
    end
    assert_response :unprocessable_content
    assert_equal ["Cacauets", false], pau.reload.then { [it.allergies, it.photos_allowed] }
    assert_select "form [role=alert]", /Bernat Prova ho ha canviat/
    assert_select "form [role=alert] dt", "Pot sortir a les fotos?"
    assert_select "form [role=alert] dd", I18n.t("gestio.families.children.form.refused", locale: :ca)
    assert_select "textarea[name='child[allergies]']", "Cap"

    patch gestio_family_child_path(family, pau), params: {settings_read:, child: typed}
    assert_redirected_to gestio_family_path(family)
    assert_equal ["Cap", true], pau.reload.then { [it.allergies, it.photos_allowed] }
  end

  test "a form opened before two contacts were joined does not take away what the other one brought" do
    roger = contacts(:roger)
    get edit_gestio_contact_path(roger)
    Contact::Merge.new(roger, Contact.for("roger@example.com")).call

    patch gestio_contact_path(roger), params: {settings_read:, contact: {name: "Roger Prova", email_address: "", phone: "03-0000-0000", language: "", roles: ["", "teacher"]}}
    assert_response :unprocessable_content
    assert_select "form [role=alert]", /Això ha canviat/
    assert_select "form [role=alert] dd", "roger@example.com"
    assert_select "input[name='contact[phone]'][value='03-0000-0000']"
    assert_equal ["roger@example.com", nil], roger.reload.then { [it.email_address, it.phone] }
    assert Identity.exists?(email_address: "roger@example.com")
  end

  test "a form without the address that is sent twice does not take the next address away too" do
    get edit_gestio_contact_path(@merce)
    form = {settings_read:, contact: {name: "Mercè Prova", email_address: "", phone: "090-0000-0000", language: "ca", roles: ["", "volunteer"]}}
    patch gestio_contact_path(@merce), params: form
    assert_redirected_to gestio_contact_path(@merce)
    assert_equal "merce@work.example.com", @merce.reload.email_address

    patch gestio_contact_path(@merce), params: form
    assert_response :unprocessable_content
    assert_select "form [role=alert] dd", "merce@work.example.com"
    assert_equal "merce@work.example.com", @merce.reload.email_address
  end

  test "the refused page says the language and what somebody does in words" do
    get edit_gestio_contact_path(@merce)
    other = Contact.find(@merce.id)
    assert other.save_settings({language: "ja", roles: %w[teacher volunteer]}, read: other.settings_read, by: members(:bernat))

    patch gestio_contact_path(@merce), params: {settings_read:, contact: {name: "Mercè Prova", email_address: "merce@example.com", phone: "090-0000-0000", language: "ca", roles: [""]}}
    assert_select "form [role=alert] dd", "Japonès"
    assert_select "form [role=alert] dd", "Professorat i Voluntariat"
  end

  test "what is encrypted cannot be guessed from the mark of the last save" do
    pau = children(:pau)
    assert pau.save_settings({allergies: "Llet"}, read: pau.settings_read, by: members(:anna))
    assert_not_equal Digest::SHA256.hexdigest(pau.settings.map { pau.public_send(it) }.to_json), pau.last_save.mark
  end

  test "an address that became the main one is not said to be removed" do
    delete gestio_contact_address_path(@merce, identities(:merce))
    assert_nil flash[:notice]
    delete gestio_contact_address_path(@merce, identities(:merce_work))
    assert_equal "Adreça treta.", flash[:notice]
  end

  test "whoever has only a long address can refuse photos" do
    address = "#{"a" * 60}@#{"b" * 60}.example.com"
    contact = Contact.for(address)
    get gestio_contact_path(contact)
    form = css_select("#photos form").sole
    post form["action"], params: Rack::Utils.parse_nested_query(form.css("input[type=hidden]").map { "#{it["name"]}=#{CGI.escape it["value"]}" }.join("&"))
    assert_predicate contact, :refuses_photos?
  end

  test "a contact that became the last adult is deleted with the family only after a new warning" do
    family = families(:patufet)
    get gestio_contact_path(@merce)
    assert_select "form[action='#{gestio_contact_path(@merce)}'] input[name=with_family]", 0
    delete gestio_contact_path(contacts(:jordi))
    delete gestio_contact_path(@merce)
    assert_match(/últim adult/, flash[:alert])
    assert Family.exists?(family.id)

    follow_redirect!
    assert_select "form[action='#{gestio_contact_path(@merce)}'] input[name=with_family][value=true]"
    delete gestio_contact_path(@merce), params: {with_family: true}
    assert_not Family.exists?(family.id)
    assert_not Contact.exists?(@merce.id)
  end

  test "a child is changed and deleted, and only through its own family" do
    family, pau = families(:patufet), children(:pau)
    patch gestio_family_child_path(family, pau), params: {settings_read: pau.settings_read, child: {name: "Pau Inventat", birth_date: "2021-02-28", allergies: "Cap", photos_allowed: ""}}
    assert_equal ["Cap", nil], pau.reload.then { [it.allergies, it.photos_allowed] }

    get edit_gestio_family_child_path(Family.create!, pau)
    assert_response :not_found
    delete gestio_family_child_path(family, pau)
    assert_not Child.exists?(pau.id)
  end

  private

  def settings_read = css_select("form input[name=settings_read]").sole["value"]
end
