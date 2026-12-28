require "test_helper"
require "support/patufets"
require "support/signing_up"

class FamilySignUpsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Patufets
  include SigningUp

  FIRST_STEP = "/activitats/els-castells-2126/inscripcio"

  setup { two_weeks_before_the_session }

  test "a family signs in, picks two of its three children and owes 3,000 yen" do
    get FIRST_STEP, params: {entra: 1}
    assert_redirected_to sign_in_path
    sign_in identities(:merce)
    get FIRST_STEP
    assert_equal ["Nil Inventat, 8 anys", "Pau Inventat, 5 anys", "Laia Inventada, 3 anys"], css_select("li label span:first-of-type").map { it.text.squish }
    assert_select "select", 0

    get SESSION_FORM, params: {children: [@pau.id, @nil.id]}
    assert_select "section[aria-labelledby=children] li", 2
    assert_select "section[aria-labelledby=children] li", /Pau Inventat, 5 anys\s+Al·lèrgies i comentaris: Cacauets\s+Pot sortir a les fotos\./
    assert_select "section[aria-labelledby=children] li", /Nil Inventat, 8 anys.*No fem servir fotos seves/m
    assert_select "input[name='booking[name]'][value='Mercè Prova']"
    assert_select "input[name*=attendees]", 0
    send_children @pau, @nil
    follow_redirect!
    assert_select "dd", /\A3\.000 ¥\z/
    assert_select "dd", "Pau Inventat"
    confirm

    booking = Booking.confirmed.sole
    assert_equal [contacts(:merce), 3000, [@nil, @pau]], [booking.contact, booking.total, booking.attendees.map(&:child).sort_by(&:name)]
  end

  test "the page of the booking and its mail show neither an age, a birth date nor an allergy" do
    sign_in identities(:merce)
    send_children @pau
    confirm
    deliver_mail
    reset!
    get link_of(mails.last)
    assert_select "main", /Pau Inventat/
    [response.parsed_body.css("main").text, mails.last.text_part.body.decoded].each { |text| assert_no_match(/Cacauets|5 anys|2021/, text) }
    assert_no_match(/Pau/, mails.last.text_part.body.decoded)
  end

  test "the guest list says of a saved child what its family says now, and who opened it is written down" do
    session_confirmed @pau, @nil
    @pau.update! allergies: "Ous", photos_allowed: false
    @nil.update! photos_allowed: true
    sign_in members(:anna)
    get gestio_activity_guest_list_path(@session)

    assert_select "#guests ul li", /Pau Inventat.*Sense fotos.*Al·lèrgies: Ous/m
    assert_select "#guests ul li", /Nil Inventat.*Fotos, sí/m
    assert_select "#guests", {text: /Cacauets/, count: 0}
    assert_equal [@nil, @pau], AccessRecord.where(member: members(:anna)).map(&:child).sort_by(&:name)

    travel_to @session.ends_at + 31.days
    sign_in members(:anna)
    get gestio_activity_guest_list_path(@session)
    assert_select "#guests ul li", /Pau Inventat/
    assert_select "#guests", {text: /Ous/, count: 0}
  end

  test "the file of the guest list says of a saved child what its family says now" do
    session_confirmed @pau
    @pau.update! allergies: "Ous", photos_allowed: false
    row = GuestList::Spreadsheet.new(GuestList.new(@session.reload), allergies: true).rows.sole

    assert_includes row, "Ous"
    assert_includes row, "Sense fotos"
    assert_not_includes row, "Cacauets"
  end

  test "a child that the other parent saves in the same moment is refused" do
    sign_in identities(:merce)
    give = Consent.method(:give)
    Consent.define_singleton_method(:give) do |*args, **options|
      Contact.find_by!(identity: Identity.find_by!(email_address: "jordi@example.com")).family.children.create!(name: "Ona Inventada", birth_date: "2019-05-01", test_data: true)
      give.call(*args, **options)
    end
    get new_child_path
    post children_path, params: {consent: css_select("input[name=consent]").first&.[]("value"), child: {name: "ona inventada", birth_date: "2019-05-01", photos_allowed: "true"}}

    assert_response :unprocessable_content
    assert_select "[role=alert]:not([hidden])", /#{Regexp.escape I18n.t("activerecord.errors.models.child.attributes.base.already_saved", locale: :ca)}/
  ensure
    Consent.define_singleton_method(:give, give) if give
  end

  test "typing the address of a family shows none of its children, and changes nothing" do
    get FIRST_STEP
    assert_no_match(/Pau|Laia|Nil/, response.body)
    assert_select "a[href='#{FIRST_STEP}?entra=1'][data-turbo-frame=_top]"
    assert_select "select[name='places[minor]']"

    get SESSION_FORM, params: {children: [@pau.id]}
    assert_redirected_to FIRST_STEP
    session_confirmed @pau
    get SESSION_FORM, params: {places: {infant: 1}}
    consent = css_select("input[name=consent]").sole["value"]
    post_guarded SESSION_FORM, {places: {infant: 1}, consent:, booking: {name: "Algú Prova", email_address: "merce@example.com", attendees_attributes: {"0" => {category: "infant", name: "Pau Inventat", age: 5}}}}
    assert_response :see_other
    follow_redirect!
    assert_select "h1", "Repassa-ho i confirma"
    assert_equal ["Mercè Prova", 3], [contacts(:merce).reload.name, @family.children.count]
    assert_nil Booking.held.sole.attendees.sole.child
  end

  test "the child of another family is never brought, whoever asks" do
    stranger = Family.create!.children.create!(name: "Ona Inventada", birth_date: "2019-01-01")
    sign_in identities(:merce)
    get SESSION_FORM, params: {children: [stranger.id]}
    assert_redirected_to FIRST_STEP
    get SESSION_FORM, params: {children: {"0" => "x"}}
    assert_response :see_other
    get SESSION_FORM, params: {children: [stranger.id, @pau.id]}
    assert_select "[role=alert]", /ja no es pot demanar/
    assert_no_match(/Ona/, response.body)
    send_children stranger, @pau, consent: "x"
    assert_response :unprocessable_content
    assert_empty Booking.all
  end

  test "the other parent sees the same children and the same sign-up, and cannot repeat it" do
    booking = session_confirmed(@pau)
    sign_in identities(:jordi)
    get "/compte/familia"
    assert_select "li h3", /Pau Inventat, 5 anys/
    assert_select "li##{ActionView::RecordIdentifier.dom_id booking}", /El cos i els castells.*Pau Inventat.*Inscripció confirmada/m

    get FIRST_STEP
    assert_select "input[name='children[]'][value='#{@pau.id}'][disabled]"
    assert_select "li", /Pau Inventat.*Ja hi està apuntada/m
    get SESSION_FORM, params: {children: [@nil.id]}
    send_children @pau, consent: css_select("input[name=consent]").sole["value"], name: "Jordi Prova", email_address: "jordi@example.com"
    assert_response :unprocessable_content
    assert_select "[role=alert]", /ja té una inscripció/
    assert_equal 1, Booking.count
  end

  test "going back from the last step finds the same children, and what was written" do
    sign_in identities(:merce)
    send_children @pau, @nil, name: "Mercè Nova"
    follow_redirect!
    follow_link "Canvia les dades"
    assert_response :success
    assert_equal [@nil.id, @pau.id].sort, css_select("input[type=hidden][name='children[]'], input[name='children[]'][checked]").pluck("value").uniq.sort
    assert_select "input[name='booking[name]'][value='Mercè Nova']"
    assert_select "[role=alert]:not([hidden])", 0
  end

  test "a family with one child that can come finds it ticked" do
    [@laia, @nil].each(&:destroy!)
    sign_in identities(:merce)
    get FIRST_STEP
    assert_select "input[name='children[]'][checked]", 1
  end

  test "the sessions of the past are apart, without those that were cancelled" do
    came, cancelled = session_confirmed(@pau), session_confirmed(@nil)
    waiting = booking_of(@laia).tap { assert it.wait, it.errors.full_messages.to_s }
    assert cancelled.reload.cancel
    sign_in identities(:merce)
    get family_path
    assert_select "##{ActionView::RecordIdentifier.dom_id cancelled}", /Nil Inventat.*cancel·lada/m
    travel_to @session.ends_at
    sign_in identities(:merce)
    get family_path
    assert_select "h2", "Sessions passades"
    assert_select "##{ActionView::RecordIdentifier.dom_id came}", /Pau Inventat/
    [cancelled, waiting].each { assert_select "##{ActionView::RecordIdentifier.dom_id it}", 0 }
  end

  test "a session that is called off says so in the page of the family" do
    session_confirmed @pau
    assert @session.reload.cancel(by: members(:anna))
    sign_in identities(:merce)
    get family_path
    assert_select "li", /El cos i els castells.*Pau Inventat.*Aquesta activitat s'ha anul·lat/m
  end

  test "no child can be saved while the policy about it is not published" do
    legal_texts(:data_abroad).editions.update_all state: "draft"
    sign_in identities(:merce)
    get edit_child_path(id: @pau)
    assert_redirected_to family_path
    get new_child_path
    assert_redirected_to family_path
    assert_equal "Ara mateix no es poden desar dades de criatures. Escriu-nos a info@casal.tokyo.", flash[:alert]
  end

  test "a child whom the other parent signed up meanwhile is left out, and the page says so" do
    session_confirmed @pau, by: contacts(:jordi)
    sign_in identities(:merce)
    get SESSION_FORM, params: {children: [@pau.id, @nil.id]}
    assert_select "[role=alert]", /ja té una inscripció/
    assert_equal ["Nil Inventat, 8 anys"], css_select("section[aria-labelledby=children] li p.font-bold").map { it.text.squish }
    get SESSION_FORM, params: {children: [@pau.id]}
    assert_redirected_to FIRST_STEP
    assert_match(/ja té una inscripció/, flash[:alert])
  end

  test "a family that picks children is not asked to bring an adult" do
    @session.rates.create!(category: "adult", price: 500)
    sign_in identities(:merce)
    get FIRST_STEP
    assert_select "select[name='places[adult]']"
    assert_select "select[name='places[adult]'] option[selected][value='1']", 0
  end

  test "whoever left the family keeps the link of the booking that they made" do
    session_confirmed @pau
    sign_in identities(:jordi)
    get FIRST_STEP
    assert_select "li a[href*='la-meva-inscripcio']", 1
    contacts(:merce).update! family: nil
    get FIRST_STEP
    assert_select "li", /Pau Inventat.*Ja hi està apuntada/m
    assert_select "li a[href*='la-meva-inscripcio']", 0
  end

  test "a child who is not saved yet is added on the way, and comes back ticked" do
    sign_in identities(:carla)
    get FIRST_STEP
    assert_select "main", /Encara no hi ha cap criatura desada/
    assert_select "input[type=submit]", 0
    follow_link "Afegeix una criatura"
    consent = css_select("input[name=consent]").sole["value"]
    post children_path, params: {activity: "els-castells-2126", consent: "", child: {name: "Ona Inventada", birth_date: "2019-05-01"}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /política de privacitat/
    assert_nil identities(:carla).reload.contact

    post children_path, params: {activity: "els-castells-2126", consent:, child: {name: "Ona Inventada", birth_date: "2019-05-01", allergies: "", photos_allowed: "true"}}
    child = Child.all.find { it.name == "Ona Inventada" }
    assert_redirected_to places_path(slug: "els-castells-2126", children: [child.id])
    assert_equal [identities(:carla).reload.contact.family, true], [child.family, child.photos_allowed]
    follow_redirect!
    assert_select "input[name='children[]'][checked][value='#{child.id}']"
    # With the back button, or by the other parent.
    post children_path, params: {child: {name: "ona  inventada", birth_date: "2019-05-01"}}
    assert_response :unprocessable_content
    assert_select "li", "Aquesta criatura ja està desada a la teva família."
    # The policy was accepted with the child.
    send_children child, name: "Carla Prova", email_address: "carla@example.com"
    assert_response :see_other
  end

  test "a family writes what is missing of a child, and only of its own" do
    sign_in identities(:merce)
    @laia.update_columns birth_date: nil
    get FIRST_STEP
    assert_select "li", /Laia Inventada.*Falta la data de naixement/m
    get edit_child_path(id: @laia, activity: "els-castells-2126")
    read, consent = %w[settings_read consent].map { css_select("input[name=#{it}]").sole["value"] }
    patch child_path(id: @laia), params: {settings_read: read, activity: "els-castells-2126", child: {name: "Laia Inventada", birth_date: "2023-11-05"}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /política de privacitat/
    assert_equal [nil, 0], [@laia.reload.birth_date, contacts(:merce).consents.count]
    read = css_select("input[name=settings_read]").sole["value"]
    patch child_path(id: @laia), params: {settings_read: read, activity: "els-castells-2126", child: {name: "Laia Inventada", birth_date: ""}}
    assert_response :unprocessable_content
    patch child_path(id: @laia), params: {settings_read: read, consent:, activity: "els-castells-2126", child: {name: "Laia Inventada", birth_date: "2023-11-05"}}
    assert_redirected_to places_path(slug: "els-castells-2126", children: [@laia.id])

    stranger = Family.create!.children.create!(name: "Ona Inventada")
    get edit_child_path(id: stranger)
    assert_response :not_found
    patch child_path(id: stranger), params: {child: {name: "Un altre"}}
    assert_response :not_found
  end

  test "what the other parent wrote meanwhile is shown before it is replaced" do
    sign_in identities(:merce)
    get edit_child_path(id: @pau)
    read, consent = %w[settings_read consent].map { css_select("input[name=#{it}]").sole["value"] }
    @pau.update! allergies: "Cacauets i ametlles"
    fields = {name: "Pau Inventat", birth_date: "2021-02-28", allergies: "Cap", photos_allowed: "true"}
    patch child_path(id: @pau), params: {settings_read: read, child: fields}
    assert_response :unprocessable_content
    assert_select "dl", /Al·lèrgies i comentaris:\s+Cacauets i ametlles/
    assert_equal "Cacauets i ametlles", @pau.reload.allergies

    2.times do
      patch child_path(id: @pau), params: {settings_read: css_select("input[name=settings_read]").first&.[]("value") || read, consent:, child: fields}
      assert_redirected_to family_path
      assert_equal "Cap", @pau.reload.allergies
    end
  end

  test "nobody sees a family without signing in, and each opening is written down" do
    [family_path, new_child_path, edit_child_path(id: @pau)].each do |path|
      get path
      assert_redirected_to sign_in_path
    end
    assert_empty AccessRecord.all
    sign_in identities(:jordi)
    get family_path
    assert_equal [["jordi@example.com"], 3], [AccessRecord.all.map(&:who).uniq, AccessRecord.count]
  end

  test "a family sees its page while the parts are off" do
    parts(:activities, :sign_ups).each(&:switch_off)
    sign_in identities(:merce)
    get family_path
    assert_select "li h3", /Pau Inventat/
    assert_select "a[href='/patufets/programacio']", 0
  end

  test "somebody without a family sees what they signed up for themselves" do
    booking = Booking.asked_for(@session.reload, places: {"infant" => 1}, products: {}, name: "Carla Prova", email_address: "carla@example.com", language: "ca")
    booking.attendees.sole.assign_attributes name: "Ona Inventada", age: 4
    booking.consent = Consent.read_in(booking.questions)
    assert booking.take_places, booking.errors.full_messages.to_s
    sign_in identities(:carla)
    get "/ja/compte/familia"
    assert_select "li", /体と人間の塔.*Ona Inventada/m
  end

  test "an activity that is not of the Patufets asks how many come, also of a family" do
    sign_in identities(:merce)
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "select[name='places[minor]']"
    assert_select "input[name='children[]']", 0
  end

  private

  def send_children(*children, consent: nil, **booking)
    get SESSION_FORM, params: {children: children.map(&:id)}
    consent ||= css_select("input[name=consent]").first&.[]("value")
    post_guarded SESSION_FORM, {children: children.map(&:id), consent:, booking: {name: "Mercè Prova", email_address: "merce@example.com", **booking}}.compact
  end

  def follow_link(words) = get(css_select("a").find { it.text == words }["href"])
end
