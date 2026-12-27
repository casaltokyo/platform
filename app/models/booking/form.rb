# What a booking takes from the steps of the form.
module Booking::Form
  extend ActiveSupport::Concern

  # Of each age and of each product. A larger group writes to the Casal.
  MOST_OF_ONE = 10

  included do
    # What the person was asked to accept, and what the box sent.
    attr_writer :questions
    attr_accessor :consent

    validate -> { errors.add :base, :not_accepted unless Consent.accepted?(questions, consent) }, on: :answers
  end

  class_methods do
    # The numbers come as the form sends them, by age and by the id of the product.
    def asked_for(activity, places:, products:, **)
      number = -> { it.to_i.clamp(0, MOST_OF_ONE) }
      new(activity:, **).tap do |booking|
        activity.bands_on_offer.each { |category| number[places[category]].times { booking.attendees.build(category:) } }
        activity.rates.select(&:product?).each { |rate| number[products[rate.id]].times { booking.products.build(rate:) } }
      end
    end

    # Whether the form can be shown for an activity, and finished.
    def open_for?(activity, language: I18n.locale)
      priced = activity.rates.any? { it.price.positive? }
      activity.sign_up_state == :open && activity.payable? && sentences(priced:).all? { Consent.published?(it, language:) }
    end

    # The law asks for a confirmation on paper of what is paid in advance, unless the person agrees to a mail.
    def sentences(priced:) = [:data_abroad, *(:confirmation_by_email if priced)]

    # The one that this browser holds and has not confirmed. A place that was offered is not given back by going
    # through the form again.
    def begun_in(browser, activity:) = held.find_by(activity:, browser:, offer_ends_at: nil)
  end

  def questions = @questions || []

  # How many of each, as asked_for takes them.
  def numbers = {places: pieces.grep(Attendee).map(&:category).tally, products: pieces.grep(Booking::Product).map(&:rate_id).tally}

  # Whether there is room now for all of it.
  def fits? = Activity::Capacity.of(activity, without: begun_before).fits?(self)

  def repeat_answers(other)
    assign_attributes other.slice(:name, :email_address, :phone, :language)
    theirs = other.pieces.grep(Attendee).group_by(&:category)
    attendees.each do |attendee|
      same = theirs[attendee.category]&.shift or next
      attendee.assign_attributes same.slice(:name, :age, :allergies, :photos_allowed)
    end
  end

  private

  # Whoever went back in the form and sends it again has one booking, not two.
  def begun_before = (Booking.uncached { Booking.begun_in(browser, activity:) } if browser)
end
