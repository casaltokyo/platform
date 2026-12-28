# The second step to sign up, and the page of one booking. That page has the last step while the places are held, and
# then says how the booking is. Its link never signs anybody in.
class Open::BookingsController < Open::BaseController
  include SpamGuarded
  include SignsUp

  skip_before_action :find_activity, only: :show
  # A form that stayed open is refused here, and the first step says how the sign-up is now.
  before_action(only: %i[new create]) { back_to_places(alert: (closed if request.post?)) unless Booking.open_for?(@activity) }
  guarded_against_spam only: :create
  # So that nobody fills somebody's mail. Without an address everybody would share one count.
  rate_limit to: 10, within: 1.hour, only: :create, if: -> { asked.email_address && !params[:update_numbers] }, name: "signing up", by: -> { Digest::SHA256.hexdigest(asked.email_address.to_s) }, with: :too_many_tries

  def show
    @booking = Booking.from_link(params[:secret])
  end

  def new
    begin_booking
    gone = leave_out_children
    return back_to_places(alert: gone || @booking.errors.generate_message(:base, :nobody)) if @booking.pieces.none?

    flash.now[:alert] = gone || (not_on_offer if taken_off_meanwhile?)
    if (begun = Booking.begun_in(browser, activity: @activity))
      @booking.repeat_answers begun
    elsif (contact = Current.identity&.contact)
      @booking.assign_attributes contact.slice(:name, :email_address, :phone)
    end
  end

  def create
    return try_again(not_on_offer) if taken_off_meanwhile?
    return try_again if params[:update_numbers]
    # Other numbers than those that the form was drawn with: only the person knows who does not come after all.
    return try_again(t("open.bookings.form.check_people")) unless @everybody_answered

    # Whoever asks for the list in a page that is old gets the places when there are enough.
    if asked.take_places || (params[:wait] && @booking.errors.added?(:base, :full) && @booking.wait)
      redirect_to booking_path(secret: @booking.secret), status: :see_other
    elsif @booking.errors.added?(:base, :closed)
      back_to_places alert: closed
    elsif @booking.errors.added?(:base, :full) || !@booking.on_offer?
      try_again_with_what_is_left
    else
      try_again
    end
  end

  private

  def asked = @booking || begin_booking.tap { it.assign_attributes(answers.merge(consent: params[:consent])) }

  def begin_booking
    @booking = Booking.asked_for(@activity, **numbers, children: ticked_children, language: I18n.locale, browser:, contact: Current.identity&.contact, asked_by: Current.identity)
  end

  # A page can be older than what the other parent did. Says why, or nil when all of them can come.
  def leave_out_children
    ids = @booking.children_ids
    reasons = ids.any? ? @booking.picks.select { it.reason && it.child.id.in?(ids) }.to_h { [it.child.id, it.reason] } : {}
    return if reasons.empty?

    @booking.attendees.delete(@booking.attendees.select { reasons.key?(it.child_id) })
    reasons.value?(:signed_up) ? @booking.errors.generate_message(:base, :child_signed_up) : not_on_offer
  end

  def answers
    sent = params.expect(booking: [:email_address, :language, :name, :phone, attendees_attributes: [%i[age allergies category name photos_allowed]]])
    people = sent.delete(:attendees_attributes)&.values || []
    @everybody_answered = @booking.fill_in_people(people)
    sent
  end

  # Others can have taken the last product since the numbers were read, and nobody waits for one of those.
  def try_again_with_what_is_left
    refused = @booking
    @booking = nil
    asked
    return try_again(not_on_offer) if taken_off_meanwhile?

    @booking = refused
    try_again
  end

  # The board can take an age or a product away while somebody writes, and others can take the last ones.
  def taken_off_meanwhile?
    sent_children.size > @booking.children_ids.size ||
      numbers.any? { |kind, sent| sent.any? { |key, number| number.to_i > @booking.choices[kind].fetch(key, 0) } }
  end

  def closed = Booking.new.errors.generate_message(:base, :closed)
  def not_on_offer = @booking.errors.generate_message(:base, :not_on_offer)

  # Whoever goes back in the form finds what was written, for as long as the places are held.
  def browser = session[:signing_up_as] ||= SecureRandom.uuid

  def back_to_places(alert:) = redirect_to(places_path(slug: params[:slug]), status: :see_other, alert:)
  def too_many_tries = back_to_places(alert: t("open.too_many_tries"))
end
