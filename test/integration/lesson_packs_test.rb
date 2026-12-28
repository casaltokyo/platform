require "test_helper"
require "support/guarded_forms"
require "support/sample_lesson_packs"

class LessonPacksTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include GuardedForms
  include SampleLessonPacks

  setup { LegalText.write_missing }

  test "from the link of the mail to the page to pay, and back with ten lessons" do
    pack = offered
    carry_out_all
    get URI(mails.sole.text_part.body.decoded[%r{https?://\S+el-meu-paquet\S+}]).request_uri
    assert_select "h1", "El teu paquet de classes"
    assert_equal ["Paquet de 10 classes particulars: 10 classes", "Total, impostos inclosos", "40.000 ¥"], [css_select("dd").first.text, css_select("dt")[2].text, css_select("dd")[3].text]
    assert_select "dd", "Per norma general, no tornem els diners de les classes que no facis servir."
    assert_select "input[type=checkbox]", 1
    assert_select "input[type=checkbox][checked]", 0
    assert_select "#consent-text > div", 2

    confirm
    assert_redirected_to new_payment_path
    follow_redirect!
    assert_select "dd", "Per norma general, no tornem els diners de les classes que no facis servir."
    assert_select "button[value=card]", "Compra el paquet i paga 40.000 ¥"
    assert_no_match pack.secret, response.body

    post_guarded payment_path, {way: "card", payable: pack.id, seen: pack.total}
    assert_response :success
    stripe_says "payment_intent.succeeded", Payment.sole
    get payment_check_path
    assert_redirected_to lesson_pack_path(secret: pack.secret)
    follow_redirect!
    assert_select "h1", "Les teves classes"
    assert_select "#left", "Queden 10 classes de 10"

    get css_select("a[href*='/fitxers']").sole["href"]
    assert_equal "application/pdf", response.media_type
  end

  test "whoever has a pack keeps it while the part is off" do
    pack, theirs = bought, offered
    parts(:classes).switch_off
    get lesson_pack_path(secret: theirs.secret)
    confirm
    assert_redirected_to new_payment_path
    stripe_says "payment_intent.succeeded", theirs.reload.begin_payment("card").tap(&:start)
    assert_equal "El teu paquet de classes de català està pagat", mails.last.subject

    mark pack, teacher_link, seen: 10
    get lesson_pack_path(secret: pack.secret)
    assert_select "#left", "Queden 9 classes de 10"
  end

  test "the PDF of a pack opens only with its own link" do
    pack, other = bought, bought
    file = pack.payments.sole.order_details.attachment
    get private_file_path(id: file, secret: pack.secret)
    assert_response :success
    [other.secret, ""].each do |secret|
      get private_file_path(id: file, secret:)
      assert_response :not_found
    end
  end

  test "without the box nothing goes on" do
    pack = offered
    get lesson_pack_path(secret: pack.secret)
    confirm consent: nil
    follow_redirect!

    assert_select "[role=alert]", "Marca la casella per continuar."
    assert_nil pack.reload.agreed_at
  end

  test "somebody signed in is asked only for what they have not accepted yet" do
    sign_in identities(:elna)
    questions = Consent.missing(:data_abroad)
    Consent.give contacts(:elna), questions, answer: Consent.read_in(questions), form: "class_request"
    get lesson_pack_path(secret: offered.secret)

    assert_select "#consent-text > div", 1
    assert_select "#consent-text", /correu/
  end

  test "whoever comes in by the door of the payment sees how it is, and never the link of the pack" do
    payment = paying_pack
    get payment_door_path(secret: payment.payable.generate_token_for(:paying))
    follow_redirect! while response.redirect?
    stripe_says "payment_intent.succeeded", payment
    get payment_check_path

    assert_select "h1", "Les teves classes"
    assert_select "main", /Paquet de 10 classes particulars/
    assert_no_match "el-meu-paquet", css_select("main").to_s
  end

  test "a window that is still open once the pack was paid says so, and asks for no more money" do
    payment = paying_pack
    get payment_door_path(secret: payment.payable.generate_token_for(:paying))
    stripe_says "payment_intent.succeeded", payment

    post_guarded payment_path, {way: "card", payable: payment.payable.id, seen: payment.amount}
    assert_equal [200, {"paid" => true, "done_url" => payment_check_path}], [status, response.parsed_body]
    assert_equal [payment], Payment.all
  end

  test "pupil and teacher see seven of ten, and a lesson that was called off is not there" do
    pack = with_given(3)

    [lesson_pack_path(secret: pack.secret), lessons_path(secret: teacher_link.secret)].each do |path|
      get path
      assert_select "main", /Queden 7 classes de 10/
      assert_select "main", /Una classe anul·lada no/
    end
  end

  test "a pack is seen without its link only by who signs in with its address" do
    bought
    sign_in identities(:elna)
    get account_path
    assert_select "main li", /Paquet de 10 classes particulars.*Queden 10 classes de 10/m

    sign_in identities(:carla)
    get account_path
    assert_response :success
    assert_select "main", {text: /Paquet de 10/, count: 0}
  end

  test "the link of the pack works for thirty days after its end, and then says what to do" do
    pack = bought
    travel_to (pack.expires_on + 30).noon
    get lesson_pack_path(secret: pack.secret)
    assert_select "main", /Aquest paquet va caducar el/

    travel 1.day
    get lesson_pack_path(secret: pack.secret)
    assert_select "h1", "Aquest enllaç ja no funciona"
  end

  test "the teacher marks a lesson with the personal link, once, and undoes it the same day" do
    pack = bought
    link = teacher_link
    2.times { mark pack, link, seen: 10 }
    assert_equal ["Aquest paquet ha canviat mentrestant. Mira com està ara.", 9], [flash[:alert], pack.reload.left]
    assert_equal [link], pack.lessons.map(&:personal_link)

    get lessons_path(secret: link.secret)
    assert_select "form[action*='#{pack.lessons.sole.id}'] button", "Desfés"
    travel 1.day
    get lessons_path(secret: link.secret)
    assert_select "form[action*='#{pack.lessons.sole.id}']", 0
    delete lesson_path(id: pack.lessons.sole), params: {secret: link.secret, lesson_pack_id: pack.id}
    assert_match(/només es pot desfer el mateix dia/, flash[:alert])
    assert_equal 9, pack.reload.left

    mark pack, link, seen: 9
    delete lesson_path(id: pack.lessons.reload.max_by(&:created_at)), params: {secret: link.secret, lesson_pack_id: pack.id}
    assert_equal 9, pack.reload.left
  end

  test "a teacher sees only their own pupils, by name, and nothing else of them" do
    other = Contact.create!(name: "Bruna Prova", roles: %w[teacher])
    pack = bought
    theirs = bought(contact: contacts(:merce), teacher: other)
    get lessons_path(secret: teacher_link.secret)

    assert_select "main h2", "Elna Prova"
    ["Mercè Prova", "elna@example.com", "40.000", pack.secret].each { assert_no_match it, response.body }
    contacts(:elna).update! name: nil
    get lessons_path(secret: teacher_link.secret)
    assert_select "main h2", "Alumne sense nom"
    assert_no_match "elna@example.com", response.body
    mark theirs, teacher_link, seen: 10
    assert_response :not_found
    assert_equal 10, theirs.reload.left
  end

  test "a teacher still sees for thirty days a pack that expired, and cannot mark it" do
    pack = bought
    travel_to (pack.expires_on + 30).noon
    link = teacher_link
    get lessons_path(secret: link.secret)
    assert_select "main", /Aquest paquet va caducar el/
    assert_select "main form", 0

    travel 1.day
    get lessons_path(secret: link.secret)
    assert_response :success
    assert_select "main h2", {text: "Elna Prova", count: 0}
  end

  test "the link stops when its contact is not a teacher any more, and the pack asks for no new one" do
    pack = bought
    link = teacher_link
    contacts(:roger).update! roles: []
    get lessons_path(secret: link.secret)
    assert_response :not_found

    sign_in members(:anna)
    post gestio_lesson_pack_teacher_links_path(pack)
    assert_response :not_found
    get gestio_lesson_pack_path(pack)
    assert_select "#teacher form", 1
    delete gestio_lesson_pack_teacher_link_path(pack, link)
    follow_redirect!
    assert_select "#settings"
    assert_select "#teacher", 0
  end

  test "an offer that expired says so to whoever comes in by the door, and in the lists" do
    pack = offered.tap { agree_to it }
    travel_to pack.expires_on.next_day.noon
    get payment_door_path(secret: pack.generate_token_for(:paying), redirect_status: "succeeded")
    follow_redirect!
    assert_select "h1", "Aquest paquet ha caducat"

    sign_in members(:anna)
    get gestio_lesson_packs_path
    assert_select "#offered #lesson_pack_#{pack.id}", 0
    assert_select "#over #lesson_pack_#{pack.id}", /va caducar el/m
  end

  test "an offer that cannot be paid names no way to pay" do
    pack = offered
    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_off)
    get lesson_pack_path(secret: pack.secret)
    assert_select "dt", "Total, impostos inclosos"
    assert_select "dt", {text: "Pagament", count: 0}
  end

  test "a link that was cancelled, or is of another task, opens nothing" do
    link = teacher_link
    get lessons_path(secret: teacher_link(task: "teacher_sheet").secret)
    assert_response :not_found
    link.cancel by: members(:anna)
    get lessons_path(secret: link.secret)
    assert_response :not_found
  end

  private

  def confirm(**)
    form = css_select("form[action$='/confirmacio']").sole
    post form["action"], params: {consent: form.at_css("[name=consent]")&.[]("value"), **form.css("input[type=hidden]").to_h { [it["name"].to_sym, it["value"]] }, **}.compact
  end

  def mark(pack, link, seen:) = post(lessons_path, params: {secret: link.secret, lesson_pack_id: pack.id, seen:, given_on: Date.current.to_s})
end
