require "test_helper"
require "pdf/reader"
require "support/paying"
require "support/sample_bookings"

class Payment::OrderDetailsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  PEOPLE = [{category: "adult", name: "Marcel Inventat"}, {category: "minor", name: "Pau Inventat", allergies: "Cacauets"}]

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @activity.update! asks: %w[allergies]
  end

  test "whoever pays online gets a PDF with all that the law asks for, in their language, and no name of a child" do
    editions(:chestnuts_ca).update_columns title: "Col·laboració, plaça i castanyes"
    travel_to Time.zone.local(2126, 9, 5, 23, 30)
    {"ca" => ["Confirmació de la inscripció i del pagament", "Hem acceptat la inscripció", "Col·laboració, plaça i castanyes", "divendres, 1 de novembre de 2126, 16:00", "Sala del Parc", "Import rebut", "5 de setembre de 2126", "Targeta", "カザル見本 (Casal de Prova), Carrer Inventat 1, telèfon 03-0000-0000"],
     "ja" => ["お申し込みとお支払いの確認", "お申し込みをお受けし", "2126年11月1日(金) 16:00", "公園ホール", "お支払いいただいた金額", "2126年9月5日", "カード", "カザル見本、見本県見本市1、電話 03-0000-0000"]}.each do |language, words|
      payment = paying(people: PEOPLE, aprons: 2, language:, name: "Núria Prova")
      stripe_says "payment_intent.succeeded", payment

      text = text_of(mails.last.attachments.sole)
      [*words, "Núria Prova", number(payment.amount, language)].each { assert_includes text, it }
      assert_match(/× 2/, text)
      assert_no_match(/Inventat\b(?! 1)|Cacauets|translation missing/i, text)
      [mails.last.text_part, mails.last.html_part].each do |part|
        assert_includes CGI.unescapeHTML(part.body.decoded), words.last
        assert_includes CGI.unescapeHTML(part.body.decoded), I18n.t("booking_mailer.attached", locale: language)
      end
    end
  end

  test "the file is the one that was sent, also when the mail leaves twice and the activity has moved" do
    payment = paying
    stripe_says "payment_intent.succeeded", payment
    sent = mails.last.attachments.sole.decoded
    venues(:hall).update! address: "東京都見本区別町9-9-9"

    message = payment.payable.messages.confirmation.sole
    message.update_columns state: "pending"
    assert_difference(-> { mails.size }) { message.carry_out }

    assert_equal [sent, sent], [mails.last.attachments.sole.decoded, payment.reload.order_details.download]
    assert_equal "application/pdf", payment.order_details.content_type
    assert_not_equal StoredFile::PUBLIC, payment.order_details.attachment.service_name
  end

  test "a name that the font cannot print gives way to the address, and an emoji is left out" do
    editions(:chestnuts_ca).update_columns title: "🌰 Castanyada"
    {"𠮷田 花子" => "", "Núria 김" => "", "髙﨑 美子" => "髙﨑 美子"}.each do |name, printed|
      payment = paying(name:)
      stripe_says "payment_intent.succeeded", payment
      assert_match(/A nom de\n#{printed}\n*#{payment.payable.email_address}\n.*\n ?Castanyada\n/m, text_of(mails.last.attachments.sole))
    end
  end

  test "the file is kept also when the mail does not leave" do
    payment = paying
    payment.payable.update_columns email_address: "nora"
    assert_no_difference(-> { mails.size }) { stripe_says "payment_intent.succeeded", payment }
    assert_predicate payment.reload.order_details, :attached?
  end

  test "it names what was paid, without what was taken out before" do
    booking = held(adults: 2, aprons: 1)
    booking.take_out booking.products.sole
    assert booking.go_to_pay(seen: booking.total, consent: Consent.read_in([booking.mail_question].compact))
    payment = booking.begin_payment("card").tap(&:start)
    stripe_says "payment_intent.succeeded", payment

    text = text_of(mails.last.attachments.sole)
    assert_includes text, "6.000"
    assert_not_includes text, "Davantal"
  end

  test "money that found no place gets a PDF that says so, and what it was for" do
    {"ca" => ["No hem pogut acceptar la inscripció", "ja no quedaven places", "la mateixa targeta", "Adult"], "ja" => ["お申し込みをお受けできませんでした", "定員に達していた", "同じカード", "大人"]}.each do |language, words|
      payment = paying(adults: 2, language:)
      payment.payable.update_columns state: "lapsed"
      @activity.reload.update! places: 1
      stripe_says "payment_intent.succeeded", payment

      text = text_of(mails.rfind { it.attachments.any? }.attachments.sole).squish
      [*words, "× 2", number(payment.amount, language), "03-0000-0000"].each { assert_includes text, it }
      assert_no_match(/16:00|Hem acceptat|お受けし、/, text)
      @activity.update! places: 25
    end
  end

  test "money for what the person had cancelled still says what it was for" do
    payment = paying(adults: 2, minors: 1)
    payment.payable.cancel
    payment.update_columns status: "open"
    stripe_says "payment_intent.succeeded", payment

    text = text_of(payment.reload.order_details)
    ["Castanyada", "Adult (18+) × 2", "× 1", "ja s'havia cancel·lat"].each { assert_includes text.squish, it }
  end

  test "without the name and the address of the Casal the mail waits, and the board hears of it" do
    payment = paying
    editions(:issuer_ca).update_columns state: "archived"
    editions(:issuer_ja).update_columns state: "archived"
    assert_no_difference -> { mails.size } do
      stripe_says "payment_intent.succeeded", payment
      Claimable::ATTEMPTS.times do
        travel 20.minutes
        look_for_unfinished_work
      end
    end
    message = payment.payable.messages.confirmation.sole
    assert_equal "failed", message.state
    assert_match(/Nom, adreça i telèfon/, message.incidents.sole.reason)

    editions(:issuer_ca).update_columns state: "live"
    message.try_again
    carry_out_all
    assert_equal 1, mails.last.attachments.size
  end

  test "whoever paid gets the details also when the mail could not leave before the activity was over" do
    payment = paying
    LegalText.where(purpose: "issuer").flat_map(&:editions).each { it.update_columns state: "archived" }
    stripe_says "payment_intent.succeeded", payment
    travel_to @activity.ends_at + 1.hour
    LegalText.where(purpose: "issuer").flat_map(&:editions).each { it.update_columns state: "live" }
    look_for_unfinished_work

    assert_equal [1, true], [mails.last.attachments.size, payment.reload.order_details.attached?]
    [mails.last.text_part, mails.last.html_part].each do |part|
      words = part.body.decoded
      assert_includes words, "Hem rebut el teu pagament"
      assert_no_match(/esperem|la-meva-inscripcio/, words)
    end
  end

  test "a cancellation that leaves after the activity still speaks of the cancellation" do
    booking = confirmed
    assert booking.cancel
    travel_to @activity.ends_at + 1.hour
    carry_out_all
    assert_includes mails.last.text_part.body.decoded, I18n.t("booking_mailer.cancellation.intro", locale: :ca)
  end

  test "what is only confirmed, and not paid, has no PDF" do
    confirmed
    carry_out_all

    assert_equal ["Inscripció confirmada: Castanyada", 0], [mails.last.subject, mails.last.attachments.size]
  end

  private

  def text_of(file) = PDF::Reader.new(StringIO.new(file.is_a?(Mail::Part) ? file.decoded : file.download)).pages.map(&:text).join("\n")

  def number(amount, language) = I18n.with_locale(language) { amount.to_fs(:delimited) }
end
