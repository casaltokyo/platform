require "support/guarded_forms"

# Gives money as a browser does, or without one.
module Donating
  include GuardedForms

  FORM = "/donatius/import"

  private

  def donation(amount = 3000, language: "ca", **)
    @_donations_made = @_donations_made.to_i + 1
    donation = Donation.new(amount:, language:, email_address: "donant#{@_donations_made}@example.com", **)
    questions = Consent.missing(:donation, :data_abroad)
    donation.tap { assert it.send_in(known: nil, questions:, answer: Consent.read_in(questions)), it.errors.full_messages.to_s }
  end

  # The person has paid, and Stripe has said so.
  def donated(...) = donation(...).tap { stripe_says "payment_intent.succeeded", it.begin_payment("card").tap(&:start) }.reload

  def send_donation(chosen: "other", other_amount: nil, language: "ca", consent: nil, name: "Nora Prova", email_address: "nora@example.com", **)
    path = "#{"/ja" if language == "ja"}#{FORM}"
    get path
    consent ||= css_select("input[name=consent]").first&.[]("value")
    post_guarded(path, {consent:, donation: {chosen:, other_amount:, name:, email_address:}}, **)
  end

  def start_donation(way = "card", donation: Payable.named(session[:paying]), **) = post_guarded(payment_path, {way:, payable: donation.id, seen: donation.amount}, **)
end
