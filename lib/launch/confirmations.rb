# What only a person can see, and says once with launch:confirm. Those of a part are asked only while it is on.
module Launch::Confirmations
  Question = Data.define(:name, :words, :part) do
    def asked? = part.nil? || Array(part).any? { Part.on? it }
    def to_s = "#{words} Is it so? Then: #{Launch.command "launch:confirm[#{name}]"}"
  end

  ALL = {
    alerts: "The alerts about failed copies and errors also reach an address of the board, and a trial one arrived there.",
    cloudflare_sign_in: "Every administrator of the account at Cloudflare signs in with two steps.",
    comparison: "The home page, a post, the programme of the Patufets and the donations page were compared with those of the old site, on a computer and on a phone (docs/moving_day.md says how).",
    financial_year: "The financial year of the Casal begins in #{Date::MONTHNAMES[Rails.configuration.x.financial_year_begins_in]}, as its statutes say.",
    import_counts: "The numbers that each import printed were compared with those of the old site and of the board's sheets, and they are right.",
    import_files: "The files that were prepared for the imports are deleted, on every computer where they were.",
    phones: "On a real iPhone and a real Android phone somebody opened the menu, changed the language, and signed in to the workspace with a passkey and from inside a mail program.",
    postmark_domain: "Postmark shows the domain with both of its records as verified: the signature (DKIM) and the \"Return-Path\".",
    privacy_questions: "The board decided what the privacy policy says about what stays: who opened a child's data, former members, suppliers in the manuals and names in tasks and reports. A family can delete up to ten photos at once without a member.",
    rehearsals: "The restore and the move to another machine were rehearsed, and docs/runbook.md has their dates.",
    server_limits: "On the server no copy of the data is older than 13 months, and the logs go after 30 days.",
    spam_check: "Somebody sent the form of the contact page from a browser on the live address, and it passed the check against spam.",
    without_help: "Somebody of the board who knows Wix published a post with a gallery without help."
  }.map { |name, words| Question.new(name: name.to_s, words:, part: nil) } + [
    [:assistant_account, nil, "The account at OpenRouter says \"ZDR only\" for Google and for all other models, has a monthly limit, and has everything else off that docs/parts/assistant.md names under \"The assistant\"."],
    [:class_prices, :classes, "The prices of the classes and how long each pack is valid are what the board decided."],
    [:discord_accounts, :discord, "The bot writes in the channel of the board, and each member linked their account."],
    [:inbox_mails, :inbox, "Trial mails to info@casal.tokyo from outside, and answers to them from Gmail, arrived in the right conversation."],
    [:newsletter_mail, :newsletter, "A trial issue looks right in Gmail and at one Japanese phone company, and Postmark allows \"Custom\" unsubscribes."],
    [:photo_link, :photo_uploads, "The board approved what whoever sends photos accepts, and a photo sent from a phone arrived in the folder of its activity in Drive."],
    [:social_post, :activities, "Somebody shared a draft for a social network from a real phone."],
    [:stripe_reports, %i[card_payments paypay], "The live account of Stripe has the address for its reports, with the four events that docs/first_start.md names."],
    [:wallets, :card_payments, "Apple Pay and Google Pay showed on two real phones, with the test keys."]
  ].map { |name, part, words| Question.new(name: name.to_s, words:, part:) }

  def self.waiting = ALL.select { it.asked? && !LaunchStep.done?(it.name) }
  def self.find(name) = ALL.find { it.name == name }
end
