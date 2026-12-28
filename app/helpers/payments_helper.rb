module PaymentsHelper
  # Stripe wants its script loaded from its own address, always. Outside the server a stand-in draws the fields.
  def stripe_script = Rails.configuration.x.live_services ? "https://js.stripe.com/endive/stripe.js" : asset_path("stripe.js")
  def stripe_key = Rails.configuration.x.live_services ? ServiceKeys[:stripe_publishable_key] : "stand-in"

  # Stripe has no Catalan. This is what a screen reader says inside its fields: what is seen there is ours.
  def stripe_language = {ca: "es", ja: "ja"}.fetch(I18n.locale)

  def name_of_payable(payable) = payable.is_a?(LessonPack) ? payable.title : name_of_activity(payable.activity)

  def refusals_in_words
    texts = t("open.payments.refusals")
    {**Payment::Refusal::CODES.transform_values { texts.fetch it.to_sym }, Payment::Refusal::GENERAL => texts.fetch(:general)}
  end
end
