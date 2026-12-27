require "support/guarded_forms"

# Goes through the form to sign up for the fixture chestnuts as a browser does.
module SigningUp
  include GuardedForms

  FORM = "/activitats/castanyada-2126/inscripcio/dades"

  private

  def send_answers(places: {adult: 1}, products: {}, people: [], consent: nil, language: nil, then_places: places, place: nil, **others)
    path = "#{"/ja" if language == "ja"}#{FORM}"
    get path, params: {places:, products:}
    consent ||= css_select("input[name=consent]").first&.[]("value")
    booking = {name: "Nora Prova", email_address: "nora@example.com", **others.except(:wait, :update_numbers)}
    booking[:attendees_attributes] = answers_in_the_form(people)
    post_guarded path, {places: then_places, products:, consent:, booking:, **others.slice(:wait, :update_numbers)}.compact, **{place:}.compact
  end

  # In the fields that the page shows, which begin with the oldest of those who are asked something.
  def answers_in_the_form(people)
    css_select("fieldset input[type=hidden][name$='[category]']").zip(people).to_h do |field, answers|
      [field["name"][/attendees_attributes\]\[(\d+)/, 1], {category: field["value"], **answers.to_h}]
    end
  end

  # The hidden fields that the page of the booking sends again.
  def confirm(**)
    follow_redirect! if response.redirect?
    form = css_select("form[action$='/confirmacio']").sole
    post form["action"], params: {**form.css("input[type=hidden]").to_h { [it["name"], it["value"]] }, **}
    follow_redirect!
  end

  def sign_up(**)
    send_answers(**)
    assert_response :see_other, response.parsed_body.css("[role=alert]").text
    confirm
    assert_select "h1", /Inscripció confirmada|お申し込み確定済み/
    Booking.confirmed.order(:created_at).last
  end

  def deliver_mail = perform_enqueued_jobs(only: CarryOutJob)

  def mails = Fake::PostmarkGateway.sent.pluck(:mail)

  def link_of(mail) = URI(mail.text_part.body.decoded[%r{https?://\S+la-meva-inscripcio\S+}]).request_uri
end
