require "test_helper"
require "support/donating"
require "support/paying"

class DonationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Donating
  include Paying

  setup { LegalText.write_missing }

  test "money that comes is thanked for by mail, once, with what somebody needs to find a mistake" do
    {"ca" => ["Gràcies pel teu donatiu", "3.000 ¥", /Carrer Inventat 1/], "ja" => ["ご寄付ありがとうございます", "3,000円", /見本市1/]}.each do |language, (subject, amount, issuer)|
      given = donation(language:)
      payment = given.begin_payment("card").tap(&:start)
      2.times { stripe_says "payment_intent.succeeded", payment }

      mail = mails.select { it.to == [given.email_address] }.sole
      assert_equal subject, mail.subject
      [mail.text_part, mail.html_part].each do |part|
        assert_includes part.body.decoded, amount
        assert_match issuer, part.body.decoded
      end
    end
    assert_equal %w[donation donation], BoardNotice.pluck(:kind)
  end

  test "it is not paid twice, whoever presses again" do
    given = donation
    first = given.begin_payment("card")
    assert_equal first, given.begin_payment("paypay")
    stripe_says "payment_intent.succeeded", first.tap(&:start)

    assert_not given.begin_payment("card")
    assert_equal [:paid_already], given.errors.details[:base].pluck(:error)
    assert_equal 1, given.payments.count
  end

  test "after an hour Stripe takes no more for it, and the person can begin again" do
    given = donation
    first = given.begin_payment("card").tap(&:start)
    travel 61.minutes
    assert_not given.begin_payment("card")
    assert_equal [:payment_ending], given.errors.details[:base].pluck(:error)
    perform_enqueued_jobs(only: [UnfinishedWorkJob, CarryOutJob]) { UnfinishedWorkJob.perform_later }

    assert_equal ["cancelled", "canceled"], [first.reload.status, STRIPE.intents[first.stripe_id].status]
    assert_not_equal first, given.begin_payment("card")
  end

  test "after five cards that are refused it cannot be paid online any more" do
    given = donation
    payment = given.begin_payment("card").tap(&:start)
    5.times { refuse_card payment }

    assert_equal "cancelled", payment.reload.status
    assert_not given.reload.ready_to_pay?
    assert_not given.begin_payment("card")
    assert_equal [:too_many_cards], given.errors.details[:base].pluck(:error)
  end

  test "whoever paid twice gets one of the two back from a member, once, and reads why" do
    kept, double = Array.new(2) { donated(5000, email_address: "nora@example.com") }
    payment = double.payments.sole
    refund = payment.refund_by_member(by: members(:anna), seen: 5000, reason: "double", amount: 5000, note: "Havies pagat dues vegades")
    again = payment.refund_by_member(by: members(:anna), seen: 5000, reason: "double", amount: 5000, note: "Una altra vegada")
    carry_out_all

    assert refund.persisted?
    assert_not again.persisted?
    assert_equal [{refund: refund.id, amount: 5000}], asked(:refund).map { it.slice(:refund, :amount) }
    assert_equal [5000, 0], [kept, double].map { it.payments.sole.reload.left }
    assert_equal "Devolució feta: #{the_donation}", mails.last.subject
    assert_match(/Havies pagat dues vegades/, mails.last.text_part.body.decoded)
    assert_equal 1, Contact.joins(:donations).distinct.count
  end

  test "a donation is no product, so it cannot go back as a faulty one" do
    refund = donated.payments.sole.refund_by_member(by: members(:anna), seen: 3000, reason: "faulty", amount: 3000, note: "Trencat")
    assert_not refund.persisted?
    assert_includes refund.errors, :reason
  end

  test "what Stripe can no longer give back is owed to the person, who is asked how they want it" do
    given = donated
    STRIPE.refuses_refunds = "charge_expired_for_refund"
    refund = given.payments.sole.refund_by_member(by: members(:anna), seen: 3000, reason: "mistake", amount: 3000, note: "Un zero de més")
    carry_out_all

    assert refund.reload.by_hand?
    reimbursement = given.contact.pending_reimbursement
    assert_equal [refund], reimbursement.items
    assert_equal "Com vols rebre els diners?: #{the_donation}", mails.last.subject

    refund.money_sent on: Date.current
    carry_out_all
    assert_equal "Devolució feta: #{the_donation}", mails.last.subject
    assert_match(/Ja t'hem enviat els diners/, mails.last.text_part.body.decoded)
  end

  test "the money stays when the person is deleted, and nothing of them does" do
    given = donated(3000, name: "Nora Prova")
    given.payments.sole.refund_by_member(by: members(:anna), seen: 3000, reason: "other", amount: 100, note: "Per a la Nora")
    carry_out_all
    assert given.contact.reload.destroy

    assert_equal [nil, nil, nil, nil], [given.reload.contact_id, given.name, given.email_address, given.label]
    assert_equal [3000, nil], [given.payments.sole.amount, given.payments.sole.refunds.sole.note]
  end

  test "whoever was deleted while they paid gets no mail, and the money counts" do
    given = donation
    payment = given.begin_payment("card").tap(&:start)
    given.contact.destroy!
    stripe_says "payment_intent.succeeded", payment

    assert given.reload.paid?
    assert_empty mails
    assert_equal ["done"], given.messages.pluck(:state)
    assert_empty Incident.all
  end

  test "what nobody paid goes away after a month, and what was paid or can still be paid stays" do
    begun, never_begun, given = donation, donation, donated
    ended = donation.tap { |donation| 5.times { refuse_card donation.payments.first || donation.begin_payment("card").tap(&:start) } }
    begun.begin_payment("card").start
    travel 31.days
    RetentionJob.perform_now

    assert_equal [begun, given].map(&:id).sort, Donation.pluck(:id).sort
    assert_equal [false, false], [never_begun, ended].map { Donation.exists? it.id }
  end

  test "a payment that begins while the old ones are deleted keeps its donation" do
    given = donation
    travel 31.days
    begins = ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
      next unless event.payload[:name] == "Donation Load"

      ActiveSupport::Notifications.unsubscribe begins
      Donation.find(given.id).begin_payment "card"
    end
    Donation.forget_old

    assert_equal [given], Donation.all
    assert Payment.sole.under_way?
  end

  test "whoever leaves no name is a contact without one, and the board reads the address" do
    long = "#{"a" * 60}@#{"b" * 50}.example.com"
    given = donation(email_address: long)
    assert_equal [nil, nil, long], [given.name, given.contact.name, given.label]
    assert_equal "Nora Prova", donation(name: "Nora Prova").label
  end

  test "a mail about a refund leaves only while it is true" do
    refund = by_hand
    refund.money_sent on: Date.current
    carry_out_all
    assert_equal ["Devolució feta: #{the_donation}"], about_refunds

    undone = by_hand
    undone.money_sent on: Date.current
    undone.wait_again
    carry_out_all
    assert_equal "Com vols rebre els diners?: #{the_donation}", mails.last.subject
    assert_equal 2, about_refunds.size
  end

  test "what an invented person gives is invented" do
    contact = Contact.for("nora@example.com", name: nil, language: "ca")
    contact.update! test_data: true
    assert donation(email_address: "nora@example.com").test_data
  end

  test "to Stripe go the amount and the identifier of the payment" do
    payment = donation(name: "Nora Prova").begin_payment("card").tap(&:start)
    assert_equal [{call: :start, payment: payment.id, amount: 3000, accepts: %w[card paypay]}], STRIPE.sent
  end

  test "what is paid with test keys is invented" do
    given = donation
    assert_not given.test_data
    payment = given.begin_payment("card")
    assert_equal [true, true], [given.reload.test_data, payment.test_data]
  end

  test "each refusal has its sentence in both languages" do
    used = Rails.root.glob("app/models/{donation,concerns/payable}.rb").flat_map { it.read.scan(/refuse\(:(\w+)\)|:base, :(\w+)|def (?:late|obstacle) = \(:(\w+)/) }.flatten.compact.uniq
    # The form has no second box.
    used -= %w[mail_not_accepted]
    assert_operator used.size, :>=, 6
    %w[ca ja].each do |language|
      assert_equal used.sort, I18n.t("activerecord.errors.models.donation.attributes.base", locale: language).keys.map(&:to_s).sort
    end
  end

  private

  def the_donation = "donatiu del #{I18n.l(Date.current, format: :long, locale: :ca)}"
  def about_refunds = mails.map(&:subject).grep(/diners|Devolució/)

  # A refund that Stripe has refused for good. Its mail has not left.
  def by_hand
    given = donated
    carry_out_all
    given.payments.sole.refund_by_member(by: members(:anna), seen: 3000, reason: "mistake", amount: 3000, note: "Un zero de més").tap do
      it.update! by_hand: true, state: "done"
      given.refund_by_hand it
    end
  end
end
