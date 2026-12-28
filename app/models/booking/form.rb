# What a booking takes from the steps of the form.
module Booking::Form
  extend ActiveSupport::Concern

  # Of each age and of each product. A larger group writes to the Casal.
  MOST_OF_ONE = 10

  included do
    attr_accessor :consent

    validate -> { errors.add :base, :not_accepted unless Consent.accepted?(questions, consent) }, on: :answers
  end

  class_methods do
    # The numbers come as the form sends them, by age and by the id of the product.
    def asked_for(activity, places:, products:, children: [], **)
      number = -> { it.to_i.clamp(0, MOST_OF_ONE) }
      new(activity:, **).tap do |booking|
        booking.bring children
        activity.bands_on_offer.each { |category| number[places[category]].times { booking.attendees.build(category:) } }
        stock = booking.stock_on_offer
        activity.rates.select(&:product?).each do |rate|
          [number[products[rate.id]], stock.stock_left(rate.id)].compact.min.times { booking.products.build(rate:) }
        end
      end
    end

    def open_for?(activity) = activity.sign_up_state == :open && missing_for(activity).none?

    # What the board has to do before the form can be shown, and before its mails can be complete: a way to pay, or
    # texts to publish.
    def missing_for(activity)
      texts = [:privacy, *sentences(priced: activity.priced?), :contact_phone, *(texts_to_pay(activity) if activity.priced?)]
      [*(:way_to_pay if activity.priced? && activity.pay_later.none? && !activity.pays_online?), *texts.reject { LegalText.published? it }]
    end

    def texts_to_pay(activity) = [:issuer, *(:bank_account if activity.pay_later.include?("transfer")), *(:places_full if activity.pays_online?)]

    # The law asks for a confirmation on paper of what is paid in advance, unless the person agrees to a mail.
    def sentences(priced:) = [:data_abroad, *(:confirmation_by_email if priced)]

    # The one that this browser holds and has not confirmed. A place that was offered is not given back by going
    # through the form again. When its time is over, its places go to those who wait and nobody reads its answers.
    def begun_in(browser, activity:) = last_held_in(browser, activity:)&.then { it unless it.ended }

    def last_held_in(browser, activity:) = held.eager_load(:hold).where(activity:, browser:, offer_ends_at: nil).order(:created_at, :id).last
  end

  # What the form asks, chosen before a contact is found by the address that somebody types.
  def questions = @_questions ||= Consent.missing(*self.class.sentences(priced: price_now&.positive?), contact:)

  # For whoever began when it cost nothing, and pays now.
  def mail_question = (Consent.question(:confirmation_by_email) if !agreed_to_mail && price_now&.positive?)

  # The time of what was offered or held is over, before anything has given the places back. Whoever accepted an
  # offer can do so again while it is open.
  def ended
    if offer_ends_at then :offer_ended unless offer_open?
    elsif held? && hold.over? then :too_late
    end
  end

  # Why what was offered or held cannot be confirmed now, or nil. The board can take away an age or the ways to pay,
  # or put a price before it publishes the sentence that goes with it.
  def obstacle
    return :not_on_offer unless price_now

    can_pay = ways_on_offer.any? && (agreed_to_mail || Consent.published?(:confirmation_by_email))
    :closed if price_now.positive? && !can_pay
  end

  def numbers = {places: pieces.grep(Attendee).map(&:category).tally, products: pieces.grep(Booking::Product).map(&:rate_id).tally}

  # Whether it has less than somebody asked for: the board can take an age or a product away while they write, and others
  # can take the last ones.
  def less_than?(asked) = asked.any? { |kind, sent| sent.any? { |key, number| number.to_i > choices[kind].fetch(key, 0) } }

  def capacity(without: begun_before) = Activity::Capacity.of(activity, without:)
  def fits? = capacity.fits?(self)

  # Nobody waits for a place only to get a product. Where the activity sells products alone, people wait when all of
  # them are sold out.
  def stock_on_offer
    left = capacity
    (activity.bands_on_offer.none? && left.left_to_book == 0) ? Activity::Capacity.whole(activity) : left
  end

  def repeat_answers(other)
    assign_attributes other.slice(:name, :email_address, :phone, :language)
    self.code = other.ticket_code&.code
    fill_in_people other.pieces.grep(Attendee).reject(&:child_id).map { it.slice(:category, :name, :age, :allergies, :photos_allowed) }
  end

  # By age, because the numbers can be others than when they answered. False when they are.
  def fill_in_people(answers)
    theirs = answers.group_by { it[:category] }
    asked = attendees.select(&:asked?).group_by(&:category)
    asked.each { |category, people| people.zip(theirs.fetch(category, [])) { |attendee, answer| attendee.assign_attributes answer if answer } }
    asked.transform_values(&:size) == theirs.transform_values(&:size)
  end

  private

  # Whoever went back in the form and sends it again has one booking, not two.
  # One that is still being paid after its time counts too, or both could be paid.
  def begun_before
    Booking.uncached { Booking.last_held_in(browser, activity:)&.then { it unless it.ended && !it.paying? } } if browser
  end
end
