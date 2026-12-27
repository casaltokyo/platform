require "support/guarded_forms"

# Goes through the form to sign up for the fixture chestnuts as a browser does.
module SigningUp
  include GuardedForms

  FORM = "/activitats/castanyada-2126/inscripcio/dades"

  private

  def send_answers(places: {adult: 1}, products: {}, people: [], consent: nil, language: nil, **others)
    path = "#{"/ja" if language == "ja"}#{FORM}"
    get path, params: {places:, products:}
    consent ||= css_select("input[name=consent]").first&.[]("value")
    booking = {name: "Nora Prova", email_address: "nora@example.com", **others.except(:wait, :update_numbers)}
    booking[:attendees_attributes] = people.each_with_index.to_h { |answers, index| [index.to_s, answers] } if people.any?
    post_guarded path, {places:, products:, consent:, booking:, **others.slice(:wait, :update_numbers)}.compact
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

  def mails = Fake::PostmarkGateway.sent.map { it[:mail] }

  def link_of(mail) = URI(mail.text_part.body.decoded[%r{https?://\S+la-meva-inscripcio\S+}]).request_uri
end
