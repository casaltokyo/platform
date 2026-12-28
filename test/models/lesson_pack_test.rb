require "test_helper"
require "support/sample_lesson_packs"

class LessonPackTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleLessonPacks

  setup { LegalText.write_missing }

  test "a pack for somebody who only tries the site has the mark, unless it is said" do
    PackOffer.update_all test_data: false
    contacts(:elna).update! test_data: true
    of = ->(**more) { LessonPack.of(pack_offers(:private_5), contact_id: contacts(:elna).id, **more).test_data }

    assert_equal [true, false], [of.call, of.call(test_data: false)]
    contacts(:elna).update! test_data: false
    assert_equal [false, true], [of.call, of.call(test_data: true)]
  end

  test "a pack of ten with three lessons given has seven left" do
    assert_equal 7, with_given(3).left
  end

  test "the same lesson sent twice is marked once" do
    pack = bought
    assert give(pack, seen: 10)

    assert_not give(pack, seen: 10)
    assert_equal [:changed_meanwhile], reasons(pack)
    assert_equal 9, pack.left
  end

  test "no lesson is marked when none is left, before it is paid, on a wrong day or after it expired" do
    pack = with_given(5, :private_5)
    assert_not give(pack)
    assert_equal [:none_left], reasons(pack)

    pack = offered
    assert_not give(pack)
    assert_equal [:not_paid], reasons(pack)

    pack = bought
    [Date.tomorrow, Date.yesterday].each do |given_on|
      assert_not give(pack, given_on:)
      assert_equal [[:wrong_day], 10], [reasons(pack), pack.left]
    end

    travel_to pack.expires_on.next_day.noon
    assert_not give(pack, given_on: pack.expires_on)
    assert_equal "Aquest paquet va caducar el #{I18n.l pack.expires_on, format: :long}, i ja no s'hi poden apuntar classes.", pack.errors.full_messages.sole
  end

  test "the last day still counts" do
    pack = bought
    travel_to pack.expires_on.in_time_zone.change(hour: 21)

    assert give(pack)
  end

  test "a member can give more time but not less, and never makes a long contract of it" do
    pack = bought
    assert_not pack.update(expires_on: pack.expires_on.yesterday)
    assert_match(/només pot ser més tard/, pack.reload.tap { it.update expires_on: it.expires_on.yesterday }.errors[:expires_on].sole)
    assert pack.reload.update(expires_on: 1.year.from_now)

    long = LessonPack.of(PackOffer.new(name_ca: "Paquet", name_ja: "パック", lesson_count: 12, price: 55_000, weeks: 8), contact: contacts(:elna), teacher: contacts(:roger), language: "ca")
    assert long.save
    assert long.update(expires_on: long.offered_on + 2.months)
    assert_not long.update(expires_on: long.offered_on + 2.months + 1.day)
    assert_match(/contracte llarg/, long.errors[:base].sole)
  end

  test "a pack needs a pupil with an address, and a teacher" do
    pack = LessonPack.of(pack_offers(:private_5), contact: contacts(:roger), teacher: contacts(:elna), language: "ca")

    assert_not pack.valid?
    assert_equal %i[contact_id teacher_id], pack.errors.attribute_names.sort
  end

  test "what is paid on 1 October is income of the new year's classes for adults" do
    {Time.zone.local(2027, 9, 30, 23, 50) => 2026, Time.zone.local(2027, 10, 1, 0, 10) => 2027}.each do |time, year|
      travel_to time
      activity = bought.activity

      assert_equal ["adult_classes", year, "L3"], [activity.purpose, activity.grant_year.starts_on.year, GrantLine.of(activity)]
    end
  end

  test "the day of the sale decides the year, and not the day of the offer" do
    travel_to Time.zone.local(2027, 9, 30, 12)
    pack = offered.tap { agree_to it }
    travel_to Time.zone.local(2027, 10, 1, 12)
    stripe_says "payment_intent.succeeded", pack.begin_payment("card").tap(&:start)

    assert_equal 2027, pack.reload.activity.grant_year.starts_on.year
  end

  test "nobody gets the mail of an offer that was taken back before it left" do
    offered.cancel by: members(:anna)
    carry_out_all

    assert_empty mails
  end

  test "it is paid once, with a mail that has the PDF, although Stripe says it twice" do
    payment = paying_pack
    2.times { stripe_says "payment_intent.succeeded", payment, id: "evt_#{it}" }

    offer, confirmation = mails
    assert_equal [["elna@example.com"], ["elna@example.com"]], mails.map(&:to)
    assert_equal ["El teu paquet de classes de català", "El teu paquet de classes de català està pagat"], [offer, confirmation].map(&:subject)
    assert_empty offer.attachments
    assert_equal "Confirmació del pagament.pdf", confirmation.attachments.sole.filename
    assert_match(/Paquet de 10 classes particulars: 10 classes/, confirmation.text_part.body.decoded)
    assert_match(/40\.000 ¥/, confirmation.text_part.body.decoded)
    assert_empty Refund.all
  end

  test "the mails of a Japanese pupil are in Japanese" do
    bought(language: "ja")

    assert_equal %w[カタルーニャ語レッスンパックのご案内 カタルーニャ語レッスンパックのご購入が完了しました], mails.map(&:subject)
    assert_match(/個人レッスン10回パック.*40,000円/m, mails.last.text_part.body.decoded)
    assert_match(%r{/ja/el-meu-paquet\?secret=}, mails.first.text_part.body.decoded)
  end

  test "nothing is charged before the box is accepted, for another amount or while a text is missing" do
    pack = offered
    assert_not pack.go_to_pay(seen: pack.total, consent: "")
    assert_equal [:not_accepted], reasons(pack)
    assert_not pack.begin_payment("card")
    assert_equal [:mail_not_accepted], reasons(pack)
    assert_not pack.go_to_pay(seen: pack.total - 1, consent: Consent.read_in(pack.questions(nil)))
    assert_equal [:other_total], reasons(pack)

    assert agree_to(pack)
    assert_equal %w[confirmation_by_email data_abroad], pack.contact.consents.where(form: "lesson_pack").map { it.sentence.purpose }.sort
    LegalText.of("issuer").live_editions.each(&:withdraw)
    assert_not pack.reload.begin_payment("card")
    assert_equal [:not_ready], reasons(pack)
    assert_empty Payment.all
  end

  test "the box of a page that was open before it was accepted in another is no obstacle" do
    pack = offered
    consent = Consent.read_in(questions = pack.questions(nil))
    2.times { assert pack.go_to_pay(seen: pack.total, consent:), pack.errors.full_messages.to_s }
    assert_equal questions.size, pack.contact.consents.where(form: "lesson_pack").count
  end

  test "money that comes after the pack has expired returns by itself, and the pack stays unpaid" do
    payment = paying_pack
    travel_to payment.payable.expires_on.next_day.noon
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["offered", nil], payment.payable.reload.values_at(:state, :paid_at)
    assert_equal [[payment.amount, "not_expected"]], payment.refunds.map { [it.amount, it.reason] }
  end

  test "money that comes after the offer was taken back returns by itself, with a mail and a notice" do
    payment = paying_pack
    payment.payable.cancel by: members(:anna)
    stripe_says "payment_intent.succeeded", payment

    assert_equal ["cancelled", nil], payment.payable.reload.values_at(:state, :paid_at)
    assert_equal [payment.amount], payment.refunds.map(&:amount)
    carry_out_all
    classes = payment.payable.activity
    assert_equal [0, STRIPE.fee], Activity::Income.new(classes).then { [it.total, it.fees] }
    assert_nil classes.memorandum.classes
    assert_equal ["Devolució feta: Paquet de 10 classes particulars", "No hem pogut acceptar el pagament del paquet de classes"], mails.map(&:subject).sort
    assert_equal [payment], BoardNotice.where(kind: "payment_returned").map(&:subject)
  end

  test "a member gives back a part, by the way it came or by hand, and the pupil reads why" do
    pack = bought
    payment = pack.last_payment
    refund = payment.refund_by_member(by: members(:anna), seen: payment.left, reason: "other", amount: "10000", note: "Has canviat de ciutat.")
    assert_predicate refund, :persisted?
    carry_out_all

    mail = mails.last
    assert_equal ["Devolució feta: Paquet de 10 classes particulars", [pack.email_address]], [mail.subject, mail.to]
    assert_match(/10\.000 ¥.*Has canviat de ciutat\./m, mail.text_part.decoded)
    assert_equal [payment, "paid"], [pack.reload.last_payment, pack.state]

    pack.update_columns expires_on: Date.yesterday
    assert pack.contact.destroy
    assert_nil refund.reload.note
  end

  test "what Stripe can no longer give back waits among the reimbursements, and the pupil is asked how they want it" do
    pack = bought
    STRIPE.refuses_refunds = "charge_expired_for_refund"
    pack.last_payment.refund_by_member(by: members(:anna), seen: pack.last_payment.left, reason: "other", amount: "10000", note: "Has canviat de ciutat.")
    carry_out_all

    assert_equal [Refund.sole], pack.contact.pending_reimbursement.items
    assert_equal ["Com vols rebre els diners?: Paquet de 10 classes particulars", [pack.email_address]], mails.last.then { [it.subject, it.to] }
    assert_match(/^Paquet de classes: Paquet de 10 classes particulars/, mails.last.text_part.decoded)
  end

  test "a refund that we gave up asking for is done when Stripe says so later, and the pupil hears it" do
    pack = bought
    STRIPE.status_of_refunds = "pending"
    refund = pack.last_payment.refund_by_member(by: members(:anna), seen: pack.last_payment.left, reason: "other", amount: "10000", note: "Has canviat de ciutat.")
    STRIPE.fail_with ApplicationGateway::Refused.new("Stripe: AuthenticationError 401")
    carry_out_all
    assert_equal ["failed", nil], refund.reload.values_at(:state, :refunded_at)

    STRIPE.fail_with nil
    stripe_says_of refund, "refund.updated", status: "succeeded"
    assert refund.reload.refunded_at
    assert_equal ["Devolució feta: Paquet de 10 classes particulars", [pack.email_address]], mails.last.then { [it.subject, it.to] }
  end

  test "a payment that begins on the last evening ends with the day" do
    pack = offered.tap { agree_to it }
    travel_to pack.expires_on.in_time_zone.change(hour: 23, min: 50)

    assert_in_delta pack.expires_on.end_of_day, pack.begin_payment("card").due_at, 1.second
  end

  test "what is paid cannot be taken back, and an offer that expired cannot be paid" do
    assert_not bought.cancel(by: members(:anna))

    pack = offered.tap { agree_to it }
    travel_to pack.expires_on.next_day.noon
    assert_not pack.begin_payment("card")
    assert_equal [:too_late], reasons(pack)
  end

  test "whoever has lessons to come, or gives them, stays in the contacts until they are over" do
    pack = bought
    assert_predicate pack.payments.sole.order_details, :attached?
    [contacts(:elna), contacts(:roger)].each do |contact|
      assert_not contact.destroy
      assert_match(/un paquet amb classes per fer/, contact.errors[:base].sole)
    end

    travel_to pack.expires_on.next_day.noon
    assert contacts(:elna).reload.destroy
    assert_equal [nil, "paid"], pack.reload.values_at(:contact_id, :state)
    payment = pack.payments.sole
    assert_predicate payment.order_details, :attached?
    assert_equal "Elna Prova · elna@example.com", payment.payer
  end

  test "whoever is deleted before paying leaves no offer behind" do
    pack = offered
    assert contacts(:elna).destroy

    assert_equal ["cancelled", nil], pack.reload.values_at(:state, :contact_id)
  end

  test "each refusal has its sentence in both languages" do
    used = %w[lesson_pack.rb lesson_pack/stopping.rb concerns/payable.rb].flat_map { Rails.root.join("app/models", it).read.scan(/refuse\(?\s?:(\w+)/) }.flatten.uniq
    assert_operator used.size, :>=, 10

    %w[ca ja].each { |language| assert_equal (used + %w[not_ready too_late]).sort, I18n.t("activerecord.errors.models.lesson_pack.attributes.base", locale: language).keys.map(&:to_s).sort }
  end
end
