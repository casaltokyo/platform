# The second step to sign up, and the page of one booking. That page has the last step while the places are held, and
# then says how the booking is. Its link never signs anybody in.
class Open::BookingsController < Open::BaseController
  include SpamGuarded
  include SignsUp

  skip_before_action :find_activity, only: :show
  # A form that stayed open is refused here, and the first step says how the sign-up is now.
  before_action(only: %i[new create]) { back_to_places(alert: (t("activerecord.errors.models.booking.attributes.base.closed") if request.post?)) unless Booking.open_for?(@activity) }
  guarded_against_spam only: :create
  # So that nobody fills somebody's mail.
  rate_limit to: 10, within: 1.hour, only: :create, name: "signing up", by: -> { Digest::SHA256.hexdigest(asked.email_address.to_s) }, with: :too_many_tries

  def show
    @booking = Booking.from_link(params[:secret])
  end

  def new
    begin_booking
    return back_to_places(alert: t("activerecord.errors.models.booking.attributes.base.nobody")) if @booking.pieces.none?

    if (begun = Booking.begun_in(browser, activity: @activity))
      @booking.repeat_answers begun
    elsif (contact = Current.identity&.contact)
      @booking.assign_attributes contact.slice(:name, :email_address, :phone)
    end
  end

  def create
    # The numbers changed, and what is written stays.
    return try_again if params[:update_numbers]

    if params[:wait] ? asked.wait : asked.take_places
      redirect_to booking_path(secret: @booking.secret), status: :see_other
    else
      try_again
    end
  end

  private

  def asked = @booking || begin_booking.tap { it.assign_attributes(answers.merge(consent: params[:consent])) }

  def begin_booking
    @booking = Booking.asked_for(@activity, **numbers, language: I18n.locale, browser:, contact: Current.identity&.contact)
    @booking.questions = Consent.missing(*Booking.sentences(priced: @booking.price_now.positive?), contact: Current.identity&.contact)
    @booking
  end

  # Each person is found by its place in the form, which begins with the oldest.
  def answers
    sent = params.expect(booking: [:email_address, :language, :name, :phone, attendees_attributes: [%i[age allergies name photos_allowed]]])
    people = sent.delete(:attendees_attributes)&.values || []
    @booking.attendees.zip(people) { |attendee, answers| attendee.assign_attributes answers if answers }
    sent
  end

  # Whoever goes back in the form finds what was written, for as long as the places are held.
  def browser = session[:signing_up_as] ||= SecureRandom.uuid

  def back_to_places(alert:) = redirect_to(places_path(slug: params[:slug]), status: :see_other, alert:)
  def too_many_tries = back_to_places(alert: t("open.too_many_tries"))
end
