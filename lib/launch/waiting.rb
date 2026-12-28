# What waits for a person before the site opens: approvals, choices, keys, and what no program can see.
class Launch::Waiting
  POSTMARK_TEST_TOKEN = "POSTMARK_API_TEST"
  LANGUAGES = {"ca" => "Catalan", "ja" => "Japanese"}
  NEEDED = %i[activities sign_ups mail_to_everybody]

  def initialize(mail_records: Launch::MailRecords.new, sentences: Wording.new.waiting)
    @mail_records, @sentences = mail_records, sentences
  end

  def list = [*parts, *mail, *payments, *texts, *sentences, *imports, *photos, *open_work, *assistant, *Launch::Confirmations.waiting.map(&:to_s)].compact

  private

  def parts = NEEDED.reject { Part.on? it }.map { "The part \"#{Part[it].label}\" is off. Switch it on under \"Parts\" in the workspace." }

  def mail
    token = ServiceKeys.find(:postmark_api_token)
    return ["The mail has no key, so nobody gets any. Put in the one of Postmark: bin/service_key postmark_api_token."] unless token
    return ["The mail still has the trial key of Postmark, which says yes to every mail and delivers none. Put in the real one: bin/service_key postmark_api_token."] if token == POSTMARK_TEST_TOKEN

    [
      ("The domain does not say yet that Postmark sends its mail. Add the two records that Postmark shows, and change no other." unless @mail_records.postmark?),
      ("No mail has reached an address outside #{@mail_records.domain} yet. Wait for the approval of Postmark, sign in with such an address, and run this again a minute later." unless delivered_outside?)
    ]
  rescue ApplicationGateway::Failure => error
    ["Postmark did not say whether mail arrives (#{error.message}). Run this again."]
  end

  def delivered_outside? = PostmarkGateway.current(part: nil).delivered_outside?(@mail_records.domain)

  def payments
    return unless StripeGateway.ready?(part: nil)

    wrong = case StripeGateway.wrong_keys(open: true)
    when :mixed_keys then "One key of Stripe is real and another is for trying, so nobody can pay."
    when :live_keys_on_test_address then "The keys of Stripe are the real ones, and the site has only the address for trying."
    else "The keys of Stripe are those for trying, so no payment is real." if StripeGateway.test?
    end
    ["#{wrong} Put in the real ones, and the address of visitors, as docs/first_start.md says under \"Paying online, with Stripe\"."] if wrong
  end

  def texts
    legal = LegalText.in_order.flat_map do |text|
      LANGUAGES.filter_map { |language, name| "The legal text \"#{text.label}\" is not published in #{name}. Fill in what is in square brackets and publish it, under \"Textos legals\"." unless text.live_edition(language) }
    end
    [*legal, ("The address of the association is missing. Write it under \"Adreça registrada\"." unless RegisteredAddress.known?)]
  end

  def sentences = counted(@sentences.size, "sentence of the platform is not approved", "sentences of the platform are not approved", "docs/runbook.md says how, under \"Approve the wording\".")

  def imports
    corrections = Correction::List.new
    [
      counted(Correction.waiting.count, "correction of the old texts waits", "corrections of the old texts wait", "Approve or refuse them under \"Correccions\"."),
      counted(corrections.new_texts.size, "text that the last import brought waits", "texts that the last import brought wait", "Approve them under \"Correccions\"."),
      counted(TextReading.unread.size, "old text has not been read for mistakes as it is now", "old texts have not been read for mistakes as they are now", "docs/reading_the_old_texts.md says how."),
      counted(ImportedRecord.undecided.count, "text changed both here and in the old site", "texts changed both here and in the old site", "Choose which stays, under \"La web antiga\"."),
      counted(ImportedRecord.where(theirs: nil).where.not(notes: nil).count, "old text has something that a person must look at", "old texts have something that a person must look at", "They are under \"La web antiga\"."),
      counted(ImportMatch.waiting.size, "activity can be there twice", "activities can be there twice", "Decide under \"Activitats repetides\".")
    ]
  end

  def photos
    counted(Photo.held.count, "photo waits", "photos wait", "Somebody who knows who does not want to appear looks through them under \"Fotos per mirar\".")
  end

  def open_work
    [
      counted(Incident.unsolved.count, "thing failed and is still open", "things failed and are still open", "Try them again or close them under \"Incidències\"."),
      ("Nobody is on duty for the new messages. Choose the first turns under \"Torns de guàrdia\"." if Part.on?(:inbox) && DutyTurn.member.nil?),
      ("There is no pack of classes on sale. Write the prices under \"Preus de les classes\"." if Part.on?(:classes) && PackOffer.on_sale.none?)
    ]
  end

  def assistant
    return unless OpenRouterGateway.ready?(part: nil)
    return if OpenRouterGateway.current(part: nil).keeps_nothing?

    ["The service that reads the messages and receipts is not among those that keep nothing any more. Switch the inbox off and take the key of OpenRouter out until another one is chosen."]
  rescue ApplicationGateway::Failure => error
    ["OpenRouter did not say whether the service that reads the messages keeps nothing (#{error.message}). Run this again."]
  end

  def counted(count, one, many, todo) = ("#{count} #{(count == 1) ? one : many}. #{todo}" if count.positive?)
end
