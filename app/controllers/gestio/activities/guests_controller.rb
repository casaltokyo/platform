# Somebody that a member writes down. The first step asks how many come, and the second who they are.
class Gestio::Activities::GuestsController < Gestio::BaseController
  include OneActivity

  helper_method :numbers

  def new
    @booking = begin_booking(browser: SecureRandom.uuid) if params.key?(:places) || params.key?(:products)
    return if @booking.nil?
    return choose_again(:nobody) if @booking.pieces.none?

    flash.now[:alert] = @booking.errors.generate_message(:base, :not_on_offer) if @booking.less_than?(numbers)
  end

  def create
    sent = params.expect(booking: [:browser, :email_address, :language, :name, :phone, attendees_attributes: [%i[age allergies category name photos_allowed]]])
    people = sent.delete(:attendees_attributes)&.values || []
    @booking = begin_booking(**sent.to_h.symbolize_keys)
    @booking.fill_in_people people
    return choose_again(:not_on_offer) if @booking.less_than?(numbers)

    if @booking.put_on_list(seen: params[:seen], way: params[:way].to_s, received_at: params[:received_at].presence, by: Current.member)
      redirect_to gestio_activity_guest_list_path(@activity), status: :see_other, notice: t(".done", name: @booking.name)
    else
      render :new, status: :unprocessable_content
    end
  end

  private

  def choose_again(reason)
    flash.now[:alert] = @booking.errors.generate_message(:base, reason)
    @booking = nil if @booking.pieces.none?
    render :new, status: :unprocessable_content
  end

  def begin_booking(language: "ca", **) = Booking.asked_for(@activity, **numbers, language:, **)

  # How many of each age and of each product: places[adult]=2.
  def numbers = @_numbers ||= %i[places products].to_h { [it, params[it].respond_to?(:to_unsafe_h) ? params[it].to_unsafe_h : {}] }
end
